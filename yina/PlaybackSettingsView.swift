import AppKit
import SwiftUI

/// Recent RMS measurements from the active player's decoded audio.
@MainActor final class PlaybackAudioLevels: ObservableObject {
  @Published private(set) var samples: [Double] = []
  static let count = 38

  func append(decibels: Double) {
    samples.append(min(1, pow(10, decibels / 20)))
    if samples.count > Self.count { samples.removeFirst() }
  }

  func clear() {
    if !samples.isEmpty { samples.removeAll() }
  }
}

private struct PlaybackAudioWave: View {
  @ObservedObject var levels: PlaybackAudioLevels

  var body: some View {
    Canvas { context, size in
      var path = Path()
      let first = PlaybackAudioLevels.count - levels.samples.count
      for (index, level) in levels.samples.enumerated() where level > 0 {
        let x = size.width * CGFloat(first + index) / CGFloat(PlaybackAudioLevels.count - 1)
        let halfHeight = size.height * level / 2
        path.move(to: CGPoint(x: x, y: size.height / 2 - halfHeight))
        path.addLine(to: CGPoint(x: x, y: size.height / 2 + halfHeight))
      }
      context.stroke(path, with: .color(.cyan), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

enum PlaybackSettingsTrackKind: String { case video, audio, subtitles = "sub" }

struct PlaybackSettingsChoice: Identifiable, Equatable {
  let id: Int
  let title: String
  var locale = ""
}

struct PlaybackSettingsAudioDevice: Identifiable, Equatable {
  let id: String
  let title: String
}

struct PlaybackSettingsStyle: Identifiable {
  let id: Int
  let title: String
  let preview: NSImage
  var fontName = "Helvetica"
  var bold = false
  var color = NSColor.white
  var opaqueBackground = false
}

/// Presentation values only. SwiftUI never reads mpv or resolves files while laying out.
struct PlaybackSettingsSnapshot: Equatable {
  var hasMedia = false
  var videoValues = Array(repeating: 0.0, count: 5)
  var audioGains = Array(repeating: 0.0, count: 10)
  var videoTracks: [PlaybackSettingsChoice] = []
  var audioTracks: [PlaybackSettingsChoice] = []
  var audioDevices: [PlaybackSettingsAudioDevice] = []
  var audioDevice = "auto"
  var subtitleTracks: [PlaybackSettingsChoice] = []
  var videoID = 0
  var audioID = 0
  var subtitleID = 0
  var secondarySubtitleID = 0
  var subtitleStyle = 0
  var subtitleText = ""
  var subtitleOverride = 0
  var subtitleDelay = 0.0
  var subtitleVisible = true
  var imageSubtitles = false
  var subtitleCodec: String?
  var canMoveNativeSubtitle: Bool {
    hasMedia && subtitleVisible && subtitleID > 0 && !imageSubtitles &&
      ["subrip", "srt", "text", "mov_text"].contains(subtitleCodec ?? "")
  }
  var hdrEnabled = false
  var hdrAvailable = false
  var hdrHeadroom: CGFloat = 1
  var crop = "None"
}

enum PlaybackSettingsAction {
  case image(Int, Int), equalizer([Double])
  case track(PlaybackSettingsTrackKind, Int), crop(String)
  case style(Int), subtitleOverride(Int), subtitleVisibility(Bool)
  case externalAudio, externalSubtitles, onlineSubtitles
  case audioDevice(String)
  case subtitleDelay(Double), toggleHDR
}

@MainActor
final class PlaybackSettingsModel: ObservableObject {
  @Published var section = PlaybackSettingsTrackKind.video
  var dismiss: () -> Void = {}
  let audioLevels = PlaybackAudioLevels()
  var subtitleRowMoved: (NSView) -> Void = { _ in }
  @Published var nativeSubtitlePositioned = false
  @Published var snapshot = PlaybackSettingsSnapshot()
  let styles: [PlaybackSettingsStyle]
  let overrides: [PlaybackSettingsChoice]
  var perform: (PlaybackSettingsAction) -> Void = { _ in }
  private var editing = false

  // Preserve the existing equalizer's frequency groups and gain limits. Editing
  // one group leaves the other groups (including custom ten-band gains) intact.
  static let audioBands = [0..<3, 3..<7, 7..<10]

  init(styles: [PlaybackSettingsStyle], overrides: [PlaybackSettingsChoice]) {
    self.styles = styles
    self.overrides = overrides
  }

  func receive(_ value: PlaybackSettingsSnapshot) {
    var next = value
    if editing && value.hasMedia {
      // Keep the thumb under the user's hand while accepting track, visibility,
      // and other playback changes. mpv notifications can lag a slider command.
      next.videoValues = snapshot.videoValues
      next.audioGains = snapshot.audioGains
      next.subtitleDelay = snapshot.subtitleDelay
    }
    if !value.hasMedia { editing = false }
    if next != snapshot { snapshot = next }
  }

  func setEditing(_ value: Bool) {
    editing = value
  }

  func imageBinding(_ index: Int) -> Binding<Double> {
    Binding(get: { self.snapshot.videoValues[index] }, set: { value in
      self.snapshot.videoValues[index] = value.rounded()
      self.perform(.image(index, Int(value.rounded())))
    })
  }

  func gain(_ band: Int) -> Double {
    let indices = Self.audioBands[band]
    return indices.map { snapshot.audioGains[$0] }.reduce(0, +) / Double(indices.count)
  }

  func gainBinding(_ band: Int) -> Binding<Double> {
    Binding(get: { self.gain(band) }, set: { value in
      for index in Self.audioBands[band] { self.snapshot.audioGains[index] = value.rounded() }
      self.perform(.equalizer(self.snapshot.audioGains))
    })
  }

  /// The player publishes the text already displayed by mpv; gaps use the sample.
  var subtitlePreviewText: String {
    let text = snapshot.subtitleText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard snapshot.hasMedia, snapshot.subtitleID > 0, snapshot.subtitleVisible,
          !snapshot.imageSubtitles, !text.isEmpty else { return "subtitle preview." }
    return text
  }

  func cycleSubtitleStyle(_ direction: Int) {
    guard !styles.isEmpty else { return }
    let current = styles.firstIndex { $0.id == snapshot.subtitleStyle } ?? 0
    let next = (current + direction % styles.count + styles.count) % styles.count
    snapshot.subtitleStyle = styles[next].id
    perform(.style(styles[next].id))
  }

  var subtitleTimingDescription: String {
    let delay = snapshot.subtitleDelay
    if abs(delay) < 0.05 { return "0.0 s" }
    let seconds = abs(delay).formatted(.number.precision(.fractionLength(1)))
    return "\(seconds) s \(delay < 0 ? "earlier" : "later")"
  }

  // Keep zero centered across the requested ±40-second adjustment range.
  // Expand symmetrically for larger offsets set outside this control.
  var subtitleTimingRange: ClosedRange<Double> {
    let extent = max(40, ceil(abs(snapshot.subtitleDelay)))
    return -extent...extent
  }

  func subtitleDelayBinding() -> Binding<Double> {
    Binding(get: { self.snapshot.subtitleDelay }, set: { self.setSubtitleDelay($0) })
  }

  func setSubtitleDelay(_ value: Double) {
    guard value.isFinite else { return }
    let delay = (value * 10).rounded() / 10
    snapshot.subtitleDelay = delay == 0 ? 0 : delay
    perform(.subtitleDelay(snapshot.subtitleDelay))
  }

  func nudgeSubtitleDelay(_ amount: Double) {
    setSubtitleDelay(snapshot.subtitleDelay + amount)
  }

  func resetImage() {
    for index in snapshot.videoValues.indices { imageBinding(index).wrappedValue = 0 }
  }

  func resetAudio() {
    snapshot.audioGains = Array(repeating: 0, count: 10)
    perform(.equalizer(snapshot.audioGains))
  }
}

/// The window has a fixed initial size and user-owned resizing. SwiftUI never
/// supplies window size constraints when a slider label or selection changes.
@MainActor
final class PlaybackSettingsPanel: NSPanel {
  // Playback panel dimensions belong to this window, not to SwiftUI content.
  static let preferredContentSize = NSSize(width: 740, height: 740)
  static let minimumContentSize = NSSize(width: 700, height: 600)
  static let maximumContentSize = NSSize(width: 780, height: 900)

  static func normalizedContentSize(_ proposed: NSSize, visibleSize: NSSize) -> NSSize {
    let maximumWidth = min(maximumContentSize.width, visibleSize.width)
    let maximumHeight = min(maximumContentSize.height, visibleSize.height)
    return NSSize(width: min(max(proposed.width, min(minimumContentSize.width, maximumWidth)), maximumWidth),
                  height: min(max(proposed.height, min(minimumContentSize.height, maximumHeight)), maximumHeight))
  }

  init(model: PlaybackSettingsModel) {
    super.init(contentRect: NSRect(origin: .zero, size: Self.preferredContentSize),
               styleMask: [.titled, .closable, .resizable, .miniaturizable],
               backing: .buffered, defer: false)
    title = "Quick Settings"
    isReleasedWhenClosed = false
    contentMinSize = Self.minimumContentSize
    contentMaxSize = Self.maximumContentSize
    let content = NSView()
    contentView = content
    let host = PlaybackSettingsHostingView(rootView: PlaybackSettingsView(model: model))
    host.sizingOptions = []
    host.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(host)
    let guide = contentLayoutGuide as! NSLayoutGuide
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      host.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      host.topAnchor.constraint(equalTo: guide.topAnchor),
      host.bottomAnchor.constraint(equalTo: content.bottomAnchor),
    ])
  }

  override func cancelOperation(_ sender: Any?) { performClose(sender) }

  /// Apply the same bounds after AppKit restores a legacy autosaved frame.
  /// NSWindow's resize limits do not constrain a programmatic frame restore.
  func normalizeSavedFrame() {
    guard let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
    let visible = screen.visibleFrame
    let availableContent = contentRect(forFrameRect: visible).size
    let restoredSize = contentRect(forFrameRect: frame).size
    let legacySize = restoredSize.width < Self.minimumContentSize.width ||
      restoredSize.width > Self.maximumContentSize.width ||
      restoredSize.height < Self.minimumContentSize.height ||
      restoredSize.height > Self.maximumContentSize.height
    let size = Self.normalizedContentSize(legacySize ? Self.preferredContentSize : restoredSize,
                                          visibleSize: availableContent)
    contentMinSize = NSSize(width: min(Self.minimumContentSize.width, availableContent.width),
                            height: min(Self.minimumContentSize.height, availableContent.height))
    contentMaxSize = NSSize(width: min(Self.maximumContentSize.width, availableContent.width),
                            height: min(Self.maximumContentSize.height, availableContent.height))
    var normalized = frameRect(forContentRect: NSRect(origin: .zero, size: size))
    normalized.origin.x = min(max(frame.minX, visible.minX), visible.maxX - normalized.width)
    normalized.origin.y = min(max(frame.maxY - normalized.height, visible.minY),
                              visible.maxY - normalized.height)
    setFrame(normalized, display: false)
  }
}

typealias PlaybackSettingsHostingView = NSHostingView<PlaybackSettingsView>

struct PlaybackSettingsView: View {
  @ObservedObject var model: PlaybackSettingsModel
  private let imageLabels = ["Brightness", "Contrast", "Saturation", "Gamma", "Hue"]
  private let bandLabels = ["Bass", "Mid", "Treble"]
  var body: some View {
    VStack {
      HStack {
        Picker("Quick Settings", selection: $model.section) {
          Text("Picture").tag(PlaybackSettingsTrackKind.video)
          Text("Audio").tag(PlaybackSettingsTrackKind.audio)
          Text("Subtitles").tag(PlaybackSettingsTrackKind.subtitles)
        }
        .labelsHidden().pickerStyle(.segmented)
        Button(action: model.dismiss) { Image(systemName: "xmark") }
          .buttonStyle(.borderless).accessibilityLabel("Close Quick Settings")
      }
      .padding(.horizontal)
      Form {
        switch model.section {
        case .video: videoSection
        case .audio: audioSection
        case .subtitles: subtitleSection
        }
      }
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
    }
    .padding(.top)
  }

  @ViewBuilder private var videoSection: some View {
    Section { videoMenu }
    Section("Picture adjustments") {
      Grid(horizontalSpacing: 12, verticalSpacing: 8) {
        ForEach(imageLabels.indices, id: \.self) { index in
          sliderRow(imageLabels[index], value: model.imageBinding(index), range: -100...100, unit: "")
        }
      }
      .disabled(!model.snapshot.hasMedia)
      Button("Reset", action: model.resetImage).disabled(!model.snapshot.hasMedia)
    }
  }

  @ViewBuilder private var audioSection: some View {
    Section { audioMenu }
    Section("Equalizer") {
      Grid(horizontalSpacing: 12, verticalSpacing: 8) {
        ForEach(bandLabels.indices, id: \.self) { index in
          sliderRow(bandLabels[index], value: model.gainBinding(index), range: -12...12, unit: " dB")
        }
      }
      .disabled(!model.snapshot.hasMedia)
      Button("Reset", action: model.resetAudio).disabled(!model.snapshot.hasMedia)
    }
  }

  @ViewBuilder private var subtitleSection: some View {
    Section {
        Toggle("Show subtitles", isOn: Binding(get: { model.snapshot.subtitleID > 0 && model.snapshot.subtitleVisible }, set: {
          model.snapshot.subtitleVisible = $0
          model.perform(.subtitleVisibility($0))
        }))
        .toggleStyle(.switch)
        .disabled(!model.snapshot.hasMedia || model.snapshot.subtitleID == 0)
      subtitleMenu
      Button { model.perform(.onlineSubtitles) } label: {
        Label("Find Online Subtitles…", systemImage: "magnifyingglass")
      }
        .buttonStyle(.borderless)
        .disabled(!model.snapshot.hasMedia)
    }
    Section { subtitleTiming }
    Section("Subtitle style") {
      HStack(spacing: 12) {
        Button { model.cycleSubtitleStyle(-1) } label: { Image(systemName: "chevron.left") }
          .buttonStyle(.borderless).accessibilityLabel("Previous subtitle style")
        let style = model.styles.first { $0.id == model.snapshot.subtitleStyle }
        Text(model.subtitlePreviewText)
          .font(.custom(style?.fontName ?? "Helvetica", size: 20).weight(style?.bold == true ? .bold : .regular))
          .foregroundStyle(Color(nsColor: style?.color ?? .white))
          .padding(.horizontal, style?.opaqueBackground == true ? 4 : 0)
          .background(style?.opaqueBackground == true ? Color.black : Color.clear)
          .shadow(color: .black, radius: 1)
          .frame(maxWidth: .infinity)
          .accessibilityLabel("Subtitle preview")
          .accessibilityValue(model.subtitlePreviewText)
        Button { model.cycleSubtitleStyle(1) } label: { Image(systemName: "chevron.right") }
          .buttonStyle(.borderless).accessibilityLabel("Next subtitle style")
      }
      .disabled(model.snapshot.imageSubtitles)
      if model.snapshot.imageSubtitles {
        Text("Image subtitles use their embedded appearance.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }

  }

  private var subtitleTiming: some View {
    VStack(alignment: .leading) {
      HStack {
        Text("Subtitle timing").font(.headline)
        Spacer()
        Button("Reset") { model.setSubtitleDelay(0) }
          .buttonStyle(.borderless)
          .disabled(model.snapshot.subtitleDelay == 0)
      }
      HStack {
        Button { model.nudgeSubtitleDelay(-0.1) } label: {
          Label("Earlier", systemImage: "arrow.left")
        }
        .buttonStyle(.borderless)
        .help("Show subtitles 0.1 seconds earlier")
        Slider(value: model.subtitleDelayBinding(), in: model.subtitleTimingRange, step: 0.1,
               onEditingChanged: model.setEditing) { Text("Subtitle timing") }
          .labelsHidden()
          .accessibilityValue(model.subtitleTimingDescription)
          .help("Move left to show subtitles earlier, or right to show them later")
        Button { model.nudgeSubtitleDelay(0.1) } label: {
          Label("Later", systemImage: "arrow.right")
        }
        .buttonStyle(.borderless)
        .help("Show subtitles 0.1 seconds later")
      }
      Text(model.subtitleTimingDescription)
        .font(.callout.monospacedDigit())
        .frame(maxWidth: .infinity)
      Text("If text appears after the words, move it earlier.")
        .font(.caption).foregroundStyle(.secondary)
    }
    .disabled(!model.snapshot.hasMedia || model.snapshot.subtitleID == 0)
  }

  private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
    GridRow {
      Text(label).gridColumnAlignment(.leading)
      Slider(value: value, in: range, step: 1, onEditingChanged: model.setEditing) { Text(label) }
        .labelsHidden()
        .accessibilityValue("\(Int(value.wrappedValue.rounded()))\(unit)")
      // Reserve the actual widest formatted value, rather than letting the value
      // determine the slider/window width during an edit. No invented width metric.
      Text("−100\(unit)").hidden()
        .overlay(alignment: .trailing) {
          Text("\(Int(value.wrappedValue.rounded()))\(unit)")
        }
        .monospacedDigit().foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder private var videoMenu: some View {
    Toggle("Video", isOn: Binding(get: {
      model.snapshot.videoTracks.contains { $0.id == model.snapshot.videoID }
    }, set: { enabled in
      model.perform(.track(.video, enabled ? (model.snapshot.videoTracks.first?.id ?? 0) : 0))
    }))
    .disabled(!model.snapshot.hasMedia || model.snapshot.videoTracks.isEmpty)
    trackPicker("Video track", tracks: model.snapshot.videoTracks, selected: model.snapshot.videoID, kind: .video)
    Menu("Crop") {
      Button("None") { model.perform(.crop("")) }
      ForEach(["16:9", "4:3", "1:1", "2.35:1"], id: \.self) { ratio in
        Button(ratio) { model.perform(.crop(ratio)) }
      }
    }.disabled(!model.snapshot.hasMedia)
  }

  @ViewBuilder private var audioMenu: some View {
    Toggle("Audio", isOn: Binding(get: {
      model.snapshot.audioTracks.contains { $0.id == model.snapshot.audioID }
    }, set: { enabled in
      model.perform(.track(.audio, enabled ? (model.snapshot.audioTracks.first?.id ?? 0) : 0))
    }))
    .disabled(!model.snapshot.hasMedia || model.snapshot.audioTracks.isEmpty)
    trackPicker("Audio track", tracks: model.snapshot.audioTracks, selected: model.snapshot.audioID, kind: .audio)
    Picker("Output", selection: Binding(get: { model.snapshot.audioDevice }, set: {
      model.snapshot.audioDevice = $0
      model.perform(.audioDevice($0))
    })) {
      ForEach(model.snapshot.audioDevices) { Text($0.title).tag($0.id) }
    }.disabled(!model.snapshot.hasMedia)
    Button("Load External Audio…") { model.perform(.externalAudio) }
      .disabled(!model.snapshot.hasMedia)
  }

  @ViewBuilder private var subtitleMenu: some View {
    trackPicker("Subtitle track", tracks: model.snapshot.subtitleTracks, selected: model.snapshot.subtitleID, kind: .subtitles)
    Button("Load External Subtitles…") { model.perform(.externalSubtitles) }
      .disabled(!model.snapshot.hasMedia)
    Picker("Style override", selection: Binding(get: { model.snapshot.subtitleOverride }, set: {
      model.snapshot.subtitleOverride = $0
      model.perform(.subtitleOverride($0))
    })) {
      ForEach(model.overrides) { Text($0.title).tag($0.id) }
    }
  }

  private func trackPicker(_ title: String, tracks: [PlaybackSettingsChoice], selected: Int,
                           kind: PlaybackSettingsTrackKind) -> some View {
    Menu(title) {
      ForEach(tracks) { track in
        Button {
          model.perform(.track(kind, track.id))
        } label: {
          if track.id == selected { Label(track.title, systemImage: "checkmark") }
          else { Text(track.title) }
        }
        .disabled(kind == .subtitles && track.id == model.snapshot.secondarySubtitleID)
      }
    }
    .disabled(!model.snapshot.hasMedia || tracks.isEmpty)
  }
}


/// The same card layout is used by every embedded OSC location.
struct PlaybackSettingsCards: View {
  static let preferredWidth: CGFloat = 600
  @ObservedObject var model: PlaybackSettingsModel
  @State private var cropOpen = false
  @State private var equalizerDragStart: [Int: Double] = [:]
  private let cardWidth: CGFloat = 198.8

  private func bubble<Content: View>(_ content: Content) -> some View {
    content.glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
  }

  private func trackCard(_ title: String, kind: PlaybackSettingsTrackKind,
                         tracks: [PlaybackSettingsChoice], selected: Int,
                         height: CGFloat = 138) -> some View {
    bubble(
      ZStack(alignment: .topLeading) {
        ScrollView {
          VStack(spacing: 4) {
            ForEach(tracks) { track in
              Button { model.perform(.track(kind, track.id)) } label: {
                HStack(spacing: 8) {
                  if !track.locale.isEmpty { Text(track.locale).lineLimit(1).frame(width: 30, alignment: .leading) }
                  Text(track.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(track.id == selected ? Color.white.opacity(0.25) : .clear,
                                in: RoundedRectangle(cornerRadius: 6))
                }.contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .disabled(kind == .subtitles && track.id == model.snapshot.secondarySubtitleID)
              .accessibilityAddTraits(track.id == selected ? .isSelected : [])
              .visualEffect { effect, geometry in
                let center = geometry.frame(in: .named(kind)).midY
                let edge = min((center - 23) / 12, (height - center) / 12)
                return effect.blur(radius: 4 * (1 - min(max(edge, 0), 1)))
              }
            }
          }.padding(.horizontal, 12).padding(.top, 35).padding(.bottom, 12)
            .background(TrackScrollAxis())
        }.coordinateSpace(name: kind).scrollIndicators(.hidden)
        HStack {
          Text(title)
          Spacer()
          if kind == .video {
            Button { cropOpen.toggle() } label: { Image(systemName: "crop") }
              .buttonStyle(.plain).accessibilityLabel("Crop")
              .popover(isPresented: $cropOpen, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                  ForEach(["None", "16:9", "4:3", "1:1", "2.35:1"], id: \.self) { ratio in
                    Button { model.perform(.crop(ratio)); cropOpen = false } label: {
                      HStack { Text(ratio); Spacer(); if model.snapshot.crop == ratio { Image(systemName: "checkmark") } }
                        .frame(width: 100, height: 24).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                  }
                }.padding(8)
              }
          }
        }.padding(.horizontal, 12).padding(.top, 8)
      }
      .frame(width: cardWidth, height: height)
      .clipShape(RoundedRectangle(cornerRadius: 24))
    )
  }

  private func neutralSlider(_ title: String, symbol: String, index: Int) -> some View {
    let value = model.imageBinding(index)
    let snapped = Binding<Double>(get: { value.wrappedValue }, set: { newValue in
      let next = abs(newValue) <= 5 ? 0 : newValue.rounded()
      if value.wrappedValue != 0 && next == 0 {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
      }
      value.wrappedValue = next
    })
    return bubble(VStack(alignment: .leading, spacing: 8) {
      HStack { Text(title); Spacer(); Text(String(Int(model.snapshot.videoValues[index]))).monospacedDigit().foregroundStyle(.secondary) }
      HStack(spacing: 8) {
        Image(systemName: symbol).frame(width: 24)
        Slider(value: snapped, in: -100...100, onEditingChanged: model.setEditing)
          .tint(.white).controlSize(.small).accessibilityLabel(title)
          .overlay(Rectangle().fill(.white.opacity(0.7)).frame(width: 1, height: 9).allowsHitTesting(false))
          .contextMenu { Button("Reset to Default") { model.imageBinding(index).wrappedValue = 0 } }
      }.frame(height: 18)
    }.padding(12).frame(width: cardWidth, height: 66))
  }

  private var subtitlePreview: some View {
    let style = model.styles.first { $0.id == model.snapshot.subtitleStyle }
    return HStack(spacing: 8) {
      Button { model.cycleSubtitleStyle(-1) } label: { Image(systemName: "chevron.left").frame(width: 24, height: 30).contentShape(Rectangle()) }
        .accessibilityLabel("Previous subtitle style")
      Text(model.subtitlePreviewText)
        .opacity(model.nativeSubtitlePositioned && !model.snapshot.subtitleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.snapshot.canMoveNativeSubtitle ? 0 : 1)
        .font(.custom(style?.fontName ?? "Helvetica", size: 20).weight(style?.bold == true ? .bold : .regular))
        .foregroundStyle(Color(nsColor: style?.color ?? .white))
        .padding(.horizontal, style?.opaqueBackground == true ? 4 : 0)
        .background(style?.opaqueBackground == true ? Color.black : Color.clear)
        .shadow(color: .black, radius: 1)
        .lineLimit(2).multilineTextAlignment(.center)
        .accessibilityLabel("Subtitle preview")
      Button { model.cycleSubtitleStyle(1) } label: { Image(systemName: "chevron.right").frame(width: 24, height: 30).contentShape(Rectangle()) }
        .accessibilityLabel("Next subtitle style")
    }.buttonStyle(.plain).frame(height: 44).disabled(model.snapshot.imageSubtitles)
      .background(GeometryReader { geometry in
        SubtitleRowGeometry(frameInWindow: geometry.frame(in: .global), report: model.subtitleRowMoved)
      })
  }

  private var timing: some View {
    bubble(VStack(alignment: .leading, spacing: 8) {
      HStack { Text("Subtitle timing"); Spacer(); Text(model.subtitleTimingDescription).monospacedDigit().foregroundStyle(.secondary) }
      HStack(spacing: 8) {
        Button { model.nudgeSubtitleDelay(-0.1) } label: { Image(systemName: "arrow.left") }
        Slider(value: model.subtitleDelayBinding(), in: model.subtitleTimingRange,
               onEditingChanged: model.setEditing).tint(.white).controlSize(.small)
          .accessibilityLabel("Subtitle timing").accessibilityValue(model.subtitleTimingDescription)
        Button { model.nudgeSubtitleDelay(0.1) } label: { Image(systemName: "arrow.right") }
      }.buttonStyle(.plain).frame(height: 18)
    }.padding(12).frame(width: 405.6, height: 66))
  }

  private var equalizer: some View {
    bubble(GeometryReader { geometry in
      ZStack {
        PlaybackAudioWave(levels: model.audioLevels)
        Canvas { context, size in
          func y(_ gain: Double) -> CGFloat { size.height / 2 - CGFloat(gain / 12) * size.height * 0.425 }
          let a = y(model.gain(0)), b = y(model.gain(1)), c = y(model.gain(2))
          var line = Path()
          line.move(to: CGPoint(x: 0, y: a))
          line.addCurve(to: CGPoint(x: size.width / 2, y: b), control1: CGPoint(x: size.width * 0.2, y: a), control2: CGPoint(x: size.width * 0.3, y: b))
          line.addCurve(to: CGPoint(x: size.width, y: c), control1: CGPoint(x: size.width * 0.7, y: b), control2: CGPoint(x: size.width * 0.8, y: c))
          context.stroke(line, with: .linearGradient(Gradient(colors: [.green, .yellow]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), lineWidth: 2)
        }.allowsHitTesting(false)
        HStack(spacing: 0) {
          ForEach(0..<3) { band in
            Color.clear.contentShape(Rectangle())
              .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let start = equalizerDragStart[band] ?? model.gain(band)
                if equalizerDragStart[band] == nil { equalizerDragStart[band] = start; model.setEditing(true) }
                let delta = Double(value.translation.height / max(geometry.size.height, 1)) * 24
                model.gainBinding(band).wrappedValue = min(max(start - delta, -12), 12)
              }.onEnded { _ in equalizerDragStart[band] = nil; model.setEditing(false) })
              .simultaneousGesture(TapGesture(count: 2).onEnded { model.gainBinding(band).wrappedValue = 0 })
              .accessibilityLabel(["Bass", "Mid", "Treble"][band])
              .accessibilityValue("\(Int(model.gain(band))) decibels")
          }
        }
      }
    }.frame(width: cardWidth, height: 70).frame(width: cardWidth, height: 138))
  }

  private var cards: some View {
    VStack(spacing: 8) {
      subtitlePreview
      timing
      HStack(alignment: .top, spacing: 8) {
        VStack(spacing: 6) {
          trackCard("Subtitle", kind: .subtitles, tracks: model.snapshot.subtitleTracks, selected: model.snapshot.subtitleID)
          bubble(Button { model.perform(.toggleHDR) } label: {
            HStack(spacing: 8) {
              Image(systemName: model.snapshot.hdrEnabled ? "sun.max.fill" : "sun.max")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(model.snapshot.hdrEnabled ? Color.cyan : Color.white)
                .frame(width: 40, height: 40)
                .background(model.snapshot.hdrEnabled
                            ? Color(nsColor: NSColor(red: 1, green: 1, blue: 1, alpha: 1,
                                                     linearExposure: model.snapshot.hdrHeadroom))
                            : Color.white.opacity(0.3), in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 1))
              VStack(alignment: .leading, spacing: 1) { Text("HDR"); Text(!model.snapshot.hdrAvailable ? "Unavailable" : (model.snapshot.hdrEnabled ? "On" : "Off")).foregroundStyle(.white) }
              Spacer(minLength: 0)
            }.padding(12).frame(width: cardWidth, height: 66).contentShape(Rectangle())
          }.buttonStyle(HDRButtonStyle()).disabled(!model.snapshot.hdrAvailable)
            .allowedDynamicRange(model.snapshot.hdrHeadroom > 1 ? .high : .standard))
        }
        VStack(spacing: 6) {
          trackCard("Audio", kind: .audio, tracks: model.snapshot.audioTracks, selected: model.snapshot.audioID)
          trackCard("Video", kind: .video, tracks: model.snapshot.videoTracks, selected: model.snapshot.videoID, height: 69)
        }
      }
      HStack(alignment: .top, spacing: 8) {
        VStack(spacing: 6) { equalizer; neutralSlider("Saturation", symbol: "drop.fill", index: 2) }
        VStack(spacing: 6) {
          neutralSlider("Brightness", symbol: "sun.max", index: 0)
          neutralSlider("Contrast", symbol: "circle.lefthalf.filled", index: 1)
          neutralSlider("Gamma", symbol: "chart.xyaxis.line", index: 3)
        }
      }
    }.font(.system(size: 12)).foregroundStyle(.white).padding(.vertical, 8)
  }

  @State private var cardSize: CGSize = .zero

  var body: some View {
    GeometryReader { viewport in
      let scale = min(1, viewport.size.height / max(1, cardSize.height),
                      viewport.size.width / max(1, cardSize.width))
      cards
        .frame(width: 2 * cardWidth + 8)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
        .scaleEffect(scale, anchor: .bottom)
        .frame(width: viewport.size.width, height: viewport.size.height, alignment: .bottom)
    }
  }
}

private struct HDRButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
  }
}

private struct TrackScrollAxis: NSViewRepresentable {
  final class Probe: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      enclosingScrollView?.usesPredominantAxisScrolling = false
      enclosingScrollView?.horizontalScrollElasticity = NSScrollView.Elasticity.none
    }
  }

  func makeNSView(context: Context) -> Probe { Probe() }
  func updateNSView(_ view: Probe, context: Context) {}
}

/// Reports the actual row in the player window as SwiftUI lays it out.
private struct SubtitleRowGeometry: NSViewRepresentable {
  let frameInWindow: CGRect
  let report: (NSView) -> Void
  func makeNSView(context: Context) -> RowView {
    let view = RowView()
    view.report = report
    return view
  }
  func updateNSView(_ view: RowView, context: Context) {
    view.report = report
    DispatchQueue.main.async { [weak view] in
      if let view { view.report(view) }
    }
  }
  final class RowView: NSView {
    var report: (NSView) -> Void = { _ in }
    override func layout() {
      super.layout()
      report(self)
    }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      report(self)
    }
  }
}
