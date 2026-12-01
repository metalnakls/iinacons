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
  private var embeddedHost: OSCSettingsHost?
  private let preferences = Preference.Observer()
  private var audioDevices: [PlaybackSettingsAudioDevice] = []
  private var audioDevice = "auto"
  private var deviceRefreshGeneration: UInt64 = 0

  private init() {
    model = PlaybackSettingsModel(styles: SubtitleStyleID.allCases.map { id in
      PlaybackSettingsStyle(id: id.rawValue, title: id == .none ? "Embedded" : id.localizedName)
    }, overrides: Preference.SubOverrideLevel.allCases.map {
      PlaybackSettingsChoice(id: $0.rawValue, title: $0.description)
    })

    super.init(window: nil)
    model.dismiss = { [weak self] in self?.dismiss() }
    model.perform = { [weak self] in self?.perform($0) }
    preferences.addAll([.subStyle, .subOverrideLevel, .subVisibility]) { [weak self] _ in
      DispatchQueue.main.async {
        self?.refresh()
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
        let host = main.mountedQuickSettingsHost ?? OSCSettingsHost { [model, weak main, controls = player.playbackControls,
                                                                       timeline = main.oscTimeline] expanded in
          PlaybackSettingsCards(model: model, expanded: expanded, dismissOutside: { main?.hideUI(force: true) },
                                displayHeadroom: { timeline.headroom }, isPlaying: { controls.button == .ready(.pause) })
        }
        embeddedHost = host
        main.setQuickSettingsHost(host)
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
      player?.mainWindow.setQuickSettingsHost(nil)
    }
    if isWindowLoaded { window?.orderOut(nil) }
    unbind()
  }


  func windowDidChangeScreen(_ notification: Notification) {
    (window as? PlaybackSettingsPanel)?.normalizeSavedFrame()
  }

  func windowWillClose(_ notification: Notification) { unbind() }

  private func unbind() {
    deviceRefreshGeneration &+= 1
    observations.forEach(NotificationCenter.default.removeObserver)
    observations.removeAll()
    model.setEditing(false)
    player = nil
    NotificationCenter.default.post(name: .yinaSidebarStatusChanged, object: nil)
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
        .yinaHDRChanged, .yinaAutoGainChanged, .yinaSubtitleTextChanged, .yinaSubScaleChanged,
        .yinaFileLoaded, .yinaPlayerStopped, .yinaPlayerShutdown,
      ]
      for name in names {
        observations.append(NotificationCenter.default.addObserver(forName: name, object: player, queue: .main) {
          [weak self] _ in
          MainActor.assumeIsolated {
            self?.refresh()
            if name == .yinaFileLoaded { self?.refreshDevices() }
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
    if let host = embeddedHost?.view, let bar = player.mainWindow.oscFloatingView,
       player.mainWindow.currentControlBar === bar, host.window != nil {
      let rect = host.convert(bar.bounds, from: bar)
      snapshot.transportTop = host.isFlipped ? rect.minY : host.bounds.height - rect.maxY
    }
    snapshot.hasMedia = info.state.active
    snapshot.videoValues = [info.brightness, info.contrast, info.saturation, info.gamma, info.hue].map(Double.init)
    snapshot.audioGains = Self.equalizerGains(from: info.audioEqFilter?.stringFormat)
    snapshot.videoTracks = tracks(.video)
    snapshot.audioTracks = tracks(.audio)
    snapshot.audioDevices = audioDevices
    snapshot.audioDevice = audioDevice
    snapshot.subtitleTracks = tracks(.sub)
    snapshot.videoID = info.vid ?? 0
    snapshot.autoGain = player.autoGainState
    snapshot.audioID = info.aid ?? 0
    snapshot.subtitleID = info.sid ?? 0
    snapshot.secondarySubtitleID = info.secondSid ?? 0
    snapshot.subtitleStyle = Preference.integer(for: .subStyle)
    snapshot.cue.text = player.subtitleText
    snapshot.cue.videoSize = player.mainWindow.displayedVideoSize ?? .zero
    snapshot.cue.font = Preference.string(for: .subTextFont) ?? "Helvetica"
    snapshot.cue.size = CGFloat(Preference.float(for: .subTextSize)) * info.subScale
    snapshot.cue.bold = Preference.bool(for: .subBold)
    snapshot.cue.italic = Preference.bool(for: .subItalic)
    snapshot.cue.outline = CGFloat(Preference.float(for: .subBorderSize)) * info.subScale
    snapshot.cue.horizontalMargin = CGFloat(Preference.float(for: .subMarginX)) * info.subScale
    snapshot.cue.margin = CGFloat(Preference.float(for: .subMarginY)) * info.subScale
    snapshot.cue.position = CGFloat(Preference.float(for: .subPos)) / 100
    snapshot.cue.horizontalAlignment = Preference.integer(for: .subAlignX)
    snapshot.cue.verticalAlignment = Preference.integer(for: .subAlignY)
    snapshot.cue.usesLetterbox = Preference.bool(for: .displayInLetterBox)
    snapshot.subtitleOverride = Preference.integer(for: .subOverrideLevel)
    snapshot.subtitleDelay = info.subDelay
    snapshot.subtitleVisible = info.isSubVisible
    snapshot.imageSubtitles = info.currentTrack(.sub)?.isImageSub == true
    snapshot.hdrAvailable = player.mainWindow.menuActionHandler?.canToggleHDR == true
    snapshot.hdrEnabled = snapshot.hdrAvailable && info.hdrEnabled
    snapshot.crop = info.unsureCrop
    model.receive(snapshot)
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
    case .toggleAutoGain: player.toggleAutoGain()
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
                          sheetWindow: embeddedHost?.view.window ?? window,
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
}
