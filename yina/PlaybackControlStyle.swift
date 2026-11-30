import AppKit
import SwiftUI
import Symbols

/// Shared native styles for controls presented over playback.
enum PlaybackControlStyle {
  struct Material {
    let appKit: NSGlassEffectView.Style
    let swiftUI: Glass
  }

  static let floatingGlass = Material(appKit: .clear, swiftUI: .clear)
  static let seekActivity = RotateSymbolEffect.rotate.clockwise.wholeSymbol

  enum Visibility {
    case appearing, disappearing

    var duration: TimeInterval {
      let key: Preference.Key = self == .appearing ? .oscDissolveAppearDuration : .oscDissolveDisappearDuration
      let maximum: Float = self == .appearing ? 0.75 : 1
      let configured = min(max(Preference.float(for: key), 0.05), maximum)
      return AccessibilityPreferences.adjustedDuration(TimeInterval(configured))
    }

    /// Reduce Motion keeps the opacity transition and omits the moving blur.
    static func usesBlur(duration: TimeInterval) -> Bool {
      duration > 0 && !AccessibilityPreferences.motionReductionEnabled
    }

    static var hiddenBlurRadius: CGFloat {
      CGFloat(min(max(Preference.float(for: .oscDissolveBlurRadius), 0), 48))
    }
  }

  /// Pressure-sensitive transport arrows use the established OSC press response.
  enum TransportPress {
    static let scale: CGFloat = 0.94
    static func duration(pressed: Bool) -> TimeInterval { pressed ? 0.1 : 0.15 }
    static func timing(pressed: Bool) -> CAMediaTimingFunction {
      CAMediaTimingFunction(name: pressed ? .easeInEaseOut : .easeOut)
    }
  }

  static let floatingArrowSide: CGFloat = 32
  static let dockedButtonSide: CGFloat = 24
  static let miniPlayerButtonSide: CGFloat = 28

  static func foreground(headroom: CGFloat) -> NSColor {
    OSCExtendedDynamicRange.color(.white, headroom: headroom)
  }
}
