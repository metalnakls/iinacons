import AppKit
import Observation
import SwiftUI

/// What pressing the control will do is meaningful even while a seek is pending.
enum PlaybackButtonState: Equatable {
  enum Action { case play, pause }

  case ready(Action)
  case seeking(Action)

  init(_ transport: PlaybackTransport) {
    let action: Action = !transport.state.active || transport.effectivePaused ? .play : .pause
    self = transport.isSeeking ? .seeking(action) : .ready(action)
  }

  var action: Action {
    switch self {
    case .ready(let action), .seeking(let action): action
    }
  }

  func displayed(showSeeking: Bool) -> Self {
    showSeeking ? self : .ready(action)
  }

  var symbol: String {
    switch self {
    case .ready(.play): "play.fill"
    case .ready(.pause): "pause.fill"
    case .seeking: "progress.indicator"
    }
  }

  var showsActivity: Bool {
    if case .seeking = self { return true }
    return false
  }
}

/// A read-only projection of one player's transport for all its playback controls.
@Observable final class PlaybackControls {
  private(set) var button: PlaybackButtonState = .ready(.play)

  func update(from transport: PlaybackTransport) {
    let next = PlaybackButtonState(transport)
    if button != next { button = next }
  }
}

/// Every state uses the same symbol box, foreground and native optical alignment.
struct PlaybackButtonGlyph: View {
  let state: PlaybackButtonState
  let foreground: Color
  let animateActivity: Bool
  @ScaledMetric(relativeTo: .body) private var side = NSFont.systemFontSize(for: .large)

  var body: some View {
    Image(systemName: state.symbol)
      .resizable()
      .scaledToFit()
      .symbolRenderingMode(.monochrome)
      .symbolEffect(PlaybackControlStyle.seekActivity, isActive: state.showsActivity && animateActivity)
      .frame(width: side, height: side)
      .foregroundStyle(foreground)
      .accessibilityHidden(true)
  }
}

struct PlaybackButton: View {
  enum Placement {
    case floating, docked, miniPlayer

    var plainButtonSide: CGFloat? {
      switch self {
      case .floating: nil // The circular glass button takes its native fitting size.
      case .docked: PlaybackControlStyle.dockedButtonSide
      case .miniPlayer: PlaybackControlStyle.miniPlayerButtonSide
      }
    }
  }

  let controls: PlaybackControls
  var placement: Placement
  var headroom: CGFloat = 1
  let togglePlayback: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(Preference.Key.disableAnimations.rawValue, store: AppEnvironment.defaults)
  private var animationsDisabled = Preference.bool(for: .disableAnimations)
  @AppStorage(Preference.Key.showSeekingThrobber.rawValue, store: AppEnvironment.defaults)
  private var showSeeking = Preference.bool(for: .showSeekingThrobber)

  /// One native action and accessibility element under every placement style.
  var button: some View {
    let state = controls.button.displayed(showSeeking: showSeeking)
    let foreground = placement == .miniPlayer ? Color.primary :
      Color(nsColor: PlaybackControlStyle.foreground(headroom: headroom))
    return Button(action: togglePlayback) {
      PlaybackButtonGlyph(state: state, foreground: foreground, animateActivity: !reduceMotion && !animationsDisabled)
        .frame(width: placement.plainButtonSide, height: placement.plainButtonSide)
        .contentShape(.rect)
    }
    .accessibilityLabel(state.action == .play ? Text("history_window.menu.play") : Text("menu.pause"))
    .accessibilityValue(state.showsActivity ? Text("main.seeking_indicator") : Text(verbatim: ""))
    .accessibilityIdentifier("PlaybackToggle")
  }

  var body: some View {
    Group {
      switch placement {
      case .floating:
        button
          .buttonStyle(.glass(PlaybackControlStyle.floatingGlass.swiftUI))
          .buttonBorderShape(.circle)
          .controlSize(.large)
      case .docked, .miniPlayer:
        button.buttonStyle(.plain)
      }
    }
    .fixedSize()
    .allowedDynamicRange(headroom > 1 ? .high : .standard)
  }
}

typealias PlaybackButtonHost = NSHostingView<PlaybackButton>
