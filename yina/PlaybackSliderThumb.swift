import SwiftUI

/// The native Slider owns input and accessibility. In HDR its thumb uses
/// the playback foreground and travels between the same end insets.
struct PlaybackSliderThumb: ViewModifier {
  let fraction: Double
  var size: CGSize? = nil
  var controlSize: NSControl.ControlSize = .small
  @State private var measuredSize = CGSize.zero
  let headroom: CGFloat

  private static let smallSize = knobSize(for: .small)
  private static let miniSize = knobSize(for: .mini)

  private static func knobSize(for controlSize: NSControl.ControlSize) -> CGSize {
    let slider = NSSlider()
    slider.controlSize = controlSize
    slider.sizeToFit()
    slider.setFrameSize(NSSize(width: 100, height: slider.frame.height))
    return (slider.cell as! NSSliderCell).knobRect(flipped: slider.isFlipped).size
  }

  func body(content: Content) -> some View {
    let size = self.size ?? measuredSize
    let extended = headroom > 1 && size.width > 0 && size.height > 0
    content
      .sliderThumbVisibility(extended ? .hidden : .visible)
      .overlay {
        if extended {
          GeometryReader { geometry in
            let width = min(size.width, geometry.size.width)
            let x = width / 2 + (geometry.size.width - width) * min(max(fraction, 0), 1)
            Capsule().fill(Color(nsColor: NSColor(red: 1, green: 1, blue: 1, alpha: 1, linearExposure: headroom)))
              .frame(width: width, height: size.height)
              .position(x: x, y: geometry.size.height / 2)
          }.allowsHitTesting(false).accessibilityHidden(true)
        }
      }
      .allowedDynamicRange(extended ? .high : .standard)
      .task(id: headroom > 1) {
        guard self.size == nil, headroom > 1 else { return }
        measuredSize = controlSize == .mini ? Self.miniSize : Self.smallSize
      }
  }
}
