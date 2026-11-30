import AppKit
import SwiftUI

/// AppKit owns a stable window; SwiftUI owns controls. Content never resizes the
/// window in response to a slider value or an asynchronous playback notification.
@MainActor
final class PlaybackSettingsWindowController: NSWindowController, NSWindowDelegate {
  private static var instance: PlaybackSettingsWindowController?
  static var shared: PlaybackSettingsWindowController {
    if let instance { return instance }
    let controller = PlaybackSettingsWindowController()
    instance = controller
    return controller
  }

  static func isShown(for player: PlayerCore) -> Bool {
    instance?.isShown(for: player) == true
  }

  let model: PlaybackSettingsModel
  private weak var player: PlayerCore?
  private var observations: [NSObjectProtocol] = []
  private var embeddedHost: NSView?
  private weak var subtitleRowView: NSView?
  private var subtitleOriginalOffset: Double?
  private weak var subtitleOffsetPlayer: PlayerCore?
  private var subtitleMotionTimer: Timer?
  private var subtitleMotionGeneration = 0
  private var subtitleOffsetGeneration = 0
  private var lastSubtitleOffset: Double?
  private var subtitleTargetOffset: Double?
  private var subtitleBaselineMargin: Double = 0
  private var subtitlePositionFraction: Double = 1
  private var subtitleScale: Double = 1
  private var audioMeterTimer: Timer?
  private var audioMeterGeneration = 0
  private var levelReadPending = false
  private let preferences = Preference.Observer()
  private var audioDevices: [PlaybackSettingsAudioDevice] = []
  private var audioDevice = "auto"
  private var deviceRefreshGeneration: UInt64 = 0

  private init() {
    model = PlaybackSettingsModel(styles: SubtitleStyleID.allCases.map { id in
      let profile = SubtitleStyles.profile(for: id)
      return PlaybackSettingsStyle(id: id.rawValue, title: id == .none ? "Embedded" : id.localizedName,
                                   preview: Self.preview(for: id), fontName: profile?.font ?? "Helvetica",
                                   bold: profile?.bold ?? false,
                                   color: profile?.textColor.flatMap(NSColor.init(mpvColorString:)) ?? .white,
                                   opaqueBackground: profile?.borderStyle == .opaqueBox)
    }, overrides: Preference.SubOverrideLevel.allCases.map {
      PlaybackSettingsChoice(id: $0.rawValue, title: $0.description)
    })

    super.init(window: nil)
    model.dismiss = { [weak self] in self?.dismiss() }
    model.subtitleRowMoved = { [weak self] view in self?.positionSubtitle(at: view) }
    model.perform = { [weak self] in self?.perform($0) }
    preferences.addAll([.subStyle, .subOverrideLevel, .subVisibility, .subMarginY, .subTextSize, .subPos]) { [weak self] _ in
      DispatchQueue.main.async {
        self?.refresh()
        if let self, self.embeddedHost != nil, let player = self.player { self.beginSubtitlePositioning(for: player) }
      }
    }
  }

  override func loadWindow() {
    let panel = PlaybackSettingsPanel(model: model)
    window = panel
    panel.delegate = self
    panel.center()
    if !AppEnvironment.isCleanStart { panel.setFrameAutosaveName("YINAPlaybackSettings") }
    panel.normalizeSavedFrame()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  static func section(for player: PlayerCore) -> PlaybackSettingsTrackKind? {
    guard let instance, instance.isShown(for: player) else { return nil }
    return instance.model.section
  }

  static func dismiss(for player: PlayerCore) {
    guard let instance, instance.isShown(for: player) else { return }
    instance.dismiss()
  }

  func show(for player: PlayerCore, section: PlaybackSettingsTrackKind? = nil, toggle: Bool = true) {
    if isShown(for: player), toggle, section == nil || section == model.section {
      dismiss()
      return
    }
    if self.player !== player { dismiss() }
    bind(to: player)
    if let section { model.section = section }
    let main = player.mainWindow!
    if main.loaded, main.window?.isVisible == true, main.pipStatus == .notInPIP, !player.disableUI,
       !main.interactiveMode.isActive, !main.liveText.isActive {
      if isWindowLoaded { window?.orderOut(nil) }
      if embeddedHost == nil {
        let host = main.mountedQuickSettingsHost ?? {
          let view = NSHostingView(rootView: PlaybackSettingsCards(model: model))
          view.sizingOptions = []
          return view
        }()
        embeddedHost = host
        main.setQuickSettingsHost(host)
        updateAudioMeter()
        beginSubtitlePositioning(for: player)
      }
      main.window?.makeKeyAndOrderFront(nil)
    } else if embeddedHost == nil {
      (window as? PlaybackSettingsPanel)?.normalizeSavedFrame()
      showWindow(nil)
      window?.makeKeyAndOrderFront(nil)
    }
    NotificationCenter.default.post(name: .yinaSidebarStatusChanged, object: nil)
  }

  func isShown(for player: PlayerCore) -> Bool {
    self.player === player && (embeddedHost != nil || (isWindowLoaded && window?.isVisible == true))
  }

  private func dismiss() {
    if embeddedHost != nil {
      embeddedHost = nil
      restoreSubtitlePosition()
      player?.mainWindow.setQuickSettingsHost(nil)
    }
    if isWindowLoaded { window?.orderOut(nil) }
    unbind()
  }


  private func beginSubtitlePositioning(for player: PlayerCore) {
    if let previous = subtitleOffsetPlayer, previous !== player, let original = subtitleOriginalOffset {
      subtitleMotionTimer?.invalidate()
      previous.mpv.setAsync("sub-margin-y-offset", .integer(Int64(original.rounded())), coalescing: true)
      subtitleOriginalOffset = nil
      lastSubtitleOffset = nil
      subtitleTargetOffset = nil
    }
    guard model.snapshot.canMoveNativeSubtitle else {
      restoreSubtitlePosition()
      return
    }
    if subtitleMotionTimer != nil && subtitleTargetOffset == subtitleOriginalOffset {
      subtitleMotionGeneration += 1
      subtitleMotionTimer?.invalidate()
      subtitleMotionTimer = nil
      subtitleTargetOffset = nil
    }
    subtitleOffsetPlayer = player
    subtitleOffsetGeneration += 1
    let generation = subtitleOffsetGeneration
    player.mpv.getStringsAsync(["sub-margin-y-offset", "sub-margin-y", "sub-pos", "sub-font-size", "sub-scale"]) { [weak self, weak player] values in
      guard let self, let player, self.player === player, self.embeddedHost != nil,
            self.subtitleOffsetGeneration == generation,
            let raw = values["sub-margin-y-offset"], let offset = Double(raw),
            let margin = values["sub-margin-y"].flatMap(Double.init),
            let position = values["sub-pos"].flatMap(Double.init),
            let fontSize = values["sub-font-size"].flatMap(Double.init),
            let scale = values["sub-scale"].flatMap(Double.init), position > 0, scale > 0 else { return }
      if self.subtitleOriginalOffset == nil { self.subtitleOriginalOffset = offset }
      self.subtitleBaselineMargin = margin + fontSize / 2
      self.subtitlePositionFraction = position / 100
      self.subtitleScale = scale
      if let row = self.subtitleRowView { self.positionSubtitle(at: row) }
    }
  }

  private func positionSubtitle(at row: NSView) {
    guard let player, let host = embeddedHost, row.window != nil,
          row.isDescendant(of: host) else { return }
    subtitleRowView = row
    guard subtitleOriginalOffset != nil, model.snapshot.canMoveNativeSubtitle else { return }
    let video = player.mainWindow.videoView
    guard video.bounds.height > 0 else { return }
    let rect = row.convert(row.bounds, to: video)
    // mpv expresses the subtitle margin in pixels scaled to a 720-point video height.
    let rowY = max(0, rect.midY) * 720 / video.bounds.height
    let target = (720 - (720 - rowY) / subtitlePositionFraction) / subtitleScale - subtitleBaselineMargin
    let value = Double(target.rounded())
    if subtitleTargetOffset != value { animateSubtitleOffset(to: value, player: player, opening: true) }
    guard !model.nativeSubtitlePositioned else { return }
    let generation = subtitleOffsetGeneration
    DispatchQueue.main.async { [weak self] in
      guard let self, self.embeddedHost != nil, self.subtitleOffsetGeneration == generation else { return }
      self.model.nativeSubtitlePositioned = true
    }
  }

  private func animateSubtitleOffset(to target: Double, player: PlayerCore, opening: Bool,
                                     completion: @escaping () -> Void = {}) {
    subtitleMotionGeneration += 1
    let generation = subtitleMotionGeneration
    subtitleMotionTimer?.invalidate()
    subtitleMotionTimer = nil
    subtitleTargetOffset = target
    let start = lastSubtitleOffset ?? subtitleOriginalOffset ?? target
    let duration = AccessibilityPreferences.motionReductionEnabled ? 0 :
      (opening ? PlaybackControlStyle.Visibility.appearing.duration : PlaybackControlStyle.Visibility.disappearing.duration)
    guard duration > 0, start != target else {
      lastSubtitleOffset = target
      player.mpv.setAsync("sub-margin-y-offset", .integer(Int64(target.rounded())), coalescing: true)
      completion()
      return
    }
    let began = Date.timeIntervalSinceReferenceDate
    subtitleMotionTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self, weak player] timer in
      MainActor.assumeIsolated {
        guard let self, let player, self.subtitleMotionGeneration == generation else { timer.invalidate(); return }
        let progress = min(1, max(0, (Date.timeIntervalSinceReferenceDate - began) / duration))
        let eased = progress * progress * (3 - 2 * progress)
        let value = (start + (target - start) * eased).rounded()
        if self.lastSubtitleOffset != value {
          self.lastSubtitleOffset = value
          player.mpv.setAsync("sub-margin-y-offset", .integer(Int64(value)), coalescing: true)
        }
        if progress >= 1 {
          timer.invalidate()
          self.subtitleMotionTimer = nil
          completion()
        }
      }
    }
    RunLoop.main.add(subtitleMotionTimer!, forMode: .common)
  }

  private func restoreSubtitlePosition() {
    subtitleOffsetGeneration += 1
    model.nativeSubtitlePositioned = false
    guard let original = subtitleOriginalOffset, let player = subtitleOffsetPlayer else {
      subtitleOriginalOffset = nil
      lastSubtitleOffset = nil
      return
    }
    animateSubtitleOffset(to: original, player: player, opening: false) { [weak self, weak player] in
      guard let self, self.subtitleOffsetPlayer === player else { return }
      self.subtitleOriginalOffset = nil
      self.subtitleOffsetPlayer = nil
      self.lastSubtitleOffset = nil
      self.subtitleTargetOffset = nil
    }
  }

  func windowDidChangeScreen(_ notification: Notification) {
    (window as? PlaybackSettingsPanel)?.normalizeSavedFrame()
  }

  func windowWillClose(_ notification: Notification) { unbind() }

  private func unbind() {
    stopAudioMeter()
    deviceRefreshGeneration &+= 1
    observations.forEach(NotificationCenter.default.removeObserver)
    observations.removeAll()
    model.setEditing(false)
    player = nil
    NotificationCenter.default.post(name: .yinaSidebarStatusChanged, object: nil)
  }

  private func stopAudioMeter() {
    audioMeterTimer?.invalidate()
    audioMeterTimer = nil
    audioMeterGeneration += 1
    levelReadPending = false
    player?.setOSCAudioMeter(false)
    model.audioLevels.clear()
  }

  private func updateAudioMeter() {
    guard let player, embeddedHost != nil, player.info.state.loaded, (player.info.aid ?? 0) > 0,
          ![Preference.Key.spdifAC3, .spdifDTS, .spdifDTSHD, .spdifEAC3, .spdifTRUEHD]
            .contains(where: { Preference.bool(for: $0) }) else {
      if audioMeterTimer != nil { stopAudioMeter() }
      return
    }
    guard audioMeterTimer == nil else { return }
    player.setOSCAudioMeter(true)
    let generation = audioMeterGeneration
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self, weak player] _ in
      MainActor.assumeIsolated {
        guard let self, let player, generation == self.audioMeterGeneration, !self.levelReadPending else { return }
        self.levelReadPending = true
        player.readOSCAudioLevel { [weak self] level in
          guard let self, generation == audioMeterGeneration else { return }
          levelReadPending = false
          if let level, !level.isNaN { model.audioLevels.append(decibels: level) }
          else { model.audioLevels.clear() }
        }
      }
    }
    audioMeterTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func bind(to player: PlayerCore) {
    if self.player !== player {
      observations.forEach(NotificationCenter.default.removeObserver)
      observations.removeAll()
      model.setEditing(false)
      self.player = player
      audioDevices = []
      audioDevice = "auto"
      deviceRefreshGeneration &+= 1
      let names: [Notification.Name] = [
        .yinaTracklistChanged, .yinaVIDChanged, .yinaAIDChanged, .yinaSIDChanged,
        .yinaVideoEqualizerChanged, .yinaAFChanged, .yinaSubVisibilityChanged, .yinaSubDelayChanged,
        .yinaSubtitleTextChanged, .yinaSubScaleChanged, .yinaHDRChanged,
        .yinaFileLoaded, .yinaPlayerStopped, .yinaPlayerShutdown,
      ]
      for name in names {
        observations.append(NotificationCenter.default.addObserver(forName: name, object: player, queue: .main) {
          [weak self] _ in
          MainActor.assumeIsolated {
            self?.refresh()
            if name == .yinaFileLoaded { self?.refreshDevices() }
            if [.yinaFileLoaded, .yinaTracklistChanged, .yinaSIDChanged, .yinaSubVisibilityChanged,
                .yinaSubScaleChanged, .yinaPlayerStopped].contains(name), let self, self.embeddedHost != nil, let player = self.player {
              self.beginSubtitlePositioning(for: player)
            }
          }
        })
      }
      refreshDevices()
    }
    refresh()
  }

  private func refresh() {
    guard let player else { return }
    let info = player.info
    func tracks(_ kind: MPVTrack.TrackType) -> [PlaybackSettingsChoice] {
      info.trackList(kind).map { track in
        PlaybackSettingsChoice(id: track.id, title: track.readableString(includingLanguage: false),
                               locale: track.lang.flatMap { $0 == "und" ? nil : $0.uppercased() } ?? "")
      }
    }
    var snapshot = PlaybackSettingsSnapshot()
    snapshot.hasMedia = info.state.active
    snapshot.videoValues = [info.brightness, info.contrast, info.saturation, info.gamma, info.hue].map(Double.init)
    snapshot.audioGains = Self.equalizerGains(from: info.audioEqFilter?.stringFormat)
    snapshot.videoTracks = tracks(.video)
    snapshot.audioTracks = tracks(.audio)
    snapshot.audioDevices = audioDevices
    snapshot.audioDevice = audioDevice
    snapshot.subtitleTracks = tracks(.sub)
    snapshot.videoID = info.vid ?? 0
    snapshot.audioID = info.aid ?? 0
    snapshot.subtitleID = info.sid ?? 0
    snapshot.secondarySubtitleID = info.secondSid ?? 0
    snapshot.subtitleStyle = Preference.integer(for: .subStyle)
    snapshot.subtitleText = player.subtitleText
    snapshot.subtitleOverride = Preference.integer(for: .subOverrideLevel)
    snapshot.subtitleDelay = info.subDelay
    snapshot.subtitleVisible = info.isSubVisible
    snapshot.imageSubtitles = info.currentTrack(.sub)?.isImageSub == true
    snapshot.subtitleCodec = info.currentTrack(.sub)?.codec
    snapshot.hdrAvailable = player.mainWindow.menuActionHandler?.canToggleHDR == true
    snapshot.hdrEnabled = snapshot.hdrAvailable && info.hdrEnabled
    if info.hdrEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled {
      snapshot.hdrHeadroom = max(1, player.mainWindow.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
    }
    snapshot.crop = info.unsureCrop
    model.receive(snapshot)
    updateAudioMeter()
  }

  private func refreshDevices(selecting device: String? = nil) {
    guard let player, player.info.state.active else { return }
    deviceRefreshGeneration &+= 1
    let generation = deviceRefreshGeneration
    let applySnapshot = { [weak self, weak player] in
      guard let self, let player, self.player === player,
            self.deviceRefreshGeneration == generation, player.info.state.active else { return }
      self.audioDevices = player.cachedAudioDevices.map {
        PlaybackSettingsAudioDevice(id: $0.name, title: $0.desc.isEmpty ? $0.name : $0.desc)
      }
      self.audioDevice = player.cachedAudioDevice
      self.refresh()
    }
    if let device { player.setAudioDevice(device, completion: applySnapshot) }
    else { player.refreshAudioDeviceSnapshot(completion: applySnapshot) }
  }

  private func perform(_ action: PlaybackSettingsAction) {
    // Appearance preferences also work before a video has been opened.
    switch action {
    case .style(let id):
      guard let style = SubtitleStyleID(rawValue: id) else { return }
      SubtitleStyles.apply(style)
      if style == .none {
        // Embedded really means the file's styling, regardless of shipped defaults.
        Preference.set(Preference.SubOverrideLevel.no.rawValue, for: .subOverrideLevel)
        Preference.set(Preference.SubOverrideLevel.no.rawValue, for: .secondarySubOverrideLevel)
      }
      refresh()
      return
    case .subtitleOverride(let value):
      Preference.set(value, for: .subOverrideLevel)
      return
    case .subtitleVisibility(let visible):
      if let player { player.requestSubtitleVisibility(visible) }
      else { Preference.set(visible, for: .subVisibility) }
      return
    default: break
    }
    guard let player, player.info.state.active else { return }
    switch action {
    case .image(let index, let value):
      let options: [PlayerCore.VideoEqualizerType] = [.brightness, .contrast, .saturation, .gamma, .hue]
      guard options.indices.contains(index) else { return }
      player.setVideoEqualizer(forOption: options[index], value: value)
    case .equalizer(let gains): player.setAudioEq(fromGains: gains)
    case .track(let kind, let id):
      let type: MPVTrack.TrackType = kind == .video ? .video : kind == .audio ? .audio : .sub
      player.setTrack(id, forType: type)
    case .crop(let ratio):
      guard player.info.videoWidth != nil, player.info.videoHeight != nil else { return }
      player.setCrop(fromString: ratio)
    case .audioDevice(let device): refreshDevices(selecting: device)
    case .subtitleDelay(let delay): player.setSubDelay(delay)
    case .toggleHDR: player.mainWindow.menuActionHandler.menuToggleHDR(.dummy)
    case .onlineSubtitles:
      player.mainWindow.menuActionHandler.menuFindOnlineSub(.dummy)
    case .externalAudio: loadExternalFile(audio: true, player: player)
    case .externalSubtitles: loadExternalFile(audio: false, player: player)
    default: break
    }
  }

  private func loadExternalFile(audio: Bool, player: PlayerCore) {
    let media = player.info.currentURL
    Utility.quickOpenPanel(title: audio ? "Load External Audio" : "Load External Subtitles",
                          chooseDir: false, dir: player.info.currentURL?.deletingLastPathComponent(),
                          sheetWindow: embeddedHost?.window ?? window,
                          allowedFileTypes: audio ? Utility.supportedFileExt[.audio]! : Utility.containsSubExt) { [weak player] url in
      guard let player, player.info.state.active, player.info.currentURL == media else { return }
      if audio { player.loadExternalAudioFile(url) }
      else { player.loadExternalSubFile(url, delay: true) }
    }
  }

  static func equalizerGains(from filter: String?) -> [Double] {
    guard let filter, let start = filter.firstIndex(of: "["), let end = filter.lastIndex(of: "]") else {
      return Array(repeating: 0, count: 10)
    }
    let values = filter[filter.index(after: start)..<end].split(separator: ",").compactMap { part -> Double? in
      guard let gain = part.split(separator: ":").first(where: { $0.hasPrefix("g=") }),
            let number = Double(gain.dropFirst(2)), number.isFinite else { return nil }
      return min(12, max(-12, number))
    }
    return values.count == 10 ? values : Array(repeating: 0, count: 10)
  }

  /// Render six immutable content samples once, never during layout or a slider
  /// update. These are illustrative subtitle samples, not custom controls.
  private static func preview(for style: SubtitleStyleID) -> NSImage {
    let size = NSSize(width: 320, height: 180) // A 16:9 video sample, independent of window geometry.
    let profile = SubtitleStyles.profile(for: style)
    return NSImage(size: size, flipped: false) { rect in
      NSGradient(starting: .darkGray, ending: .black)?.draw(in: rect, angle: -90)
      let fontSize = CGFloat(profile?.size ?? 42)
      let base = NSFont(name: profile?.font ?? "Helvetica", size: fontSize) ?? .systemFont(ofSize: fontSize)
      let font = profile?.bold == true ? NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask) : base
      let shadow = NSShadow()
      shadow.shadowColor = profile?.shadowColor.flatMap(NSColor.init(mpvColorString:)) ?? .clear
      shadow.shadowBlurRadius = CGFloat(profile?.blur ?? 0)
      shadow.shadowOffset = NSSize(width: CGFloat(profile?.shadowSize ?? 0), height: -CGFloat(profile?.shadowSize ?? 0))
      var attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: profile?.textColor.flatMap(NSColor.init(mpvColorString:)) ?? NSColor.white,
        .shadow: shadow,
      ]
      if let outline = profile?.outlineSize, outline > 0 {
        attributes[.strokeWidth] = -CGFloat(outline)
        attributes[.strokeColor] = profile?.outlineColor.flatMap(NSColor.init(mpvColorString:)) ?? NSColor.black
      }
      let sample = NSAttributedString(string: "Aa", attributes: attributes)
      let sampleSize = sample.size()
      let sampleRect = NSRect(x: rect.midX - sampleSize.width / 2, y: rect.midY - sampleSize.height / 2,
                              width: sampleSize.width, height: sampleSize.height)
      if profile?.borderStyle == .opaqueBox {
        NSColor.black.setFill()
        sampleRect.insetBy(dx: -fontSize / 4, dy: 0).fill()
      }
      sample.draw(in: sampleRect)
      return true
    }
  }
}
