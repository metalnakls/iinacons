import AppKit

/// AppKit owns tracking, accessibility and knob geometry. PlaySlider presents the native thumb.
final class PlaySliderCell: NSSliderCell {
  var compactTrack = false

  override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
    let started = super.startTracking(at: startPoint, in: controlView)
    if started { (controlView as? PlaySlider)?.trackingBegan() }
    return started
  }

  override func continueTracking(last lastPoint: NSPoint, current currentPoint: NSPoint, in controlView: NSView) -> Bool {
    let ongoing = super.continueTracking(last: lastPoint, current: currentPoint, in: controlView)
    if ongoing, currentPoint != lastPoint { (controlView as? PlaySlider)?.trackingMoved() }
    return ongoing
  }

  override func stopTracking(last lastPoint: NSPoint, current stopPoint: NSPoint, in controlView: NSView, mouseIsUp: Bool) {
    super.stopTracking(last: lastPoint, current: stopPoint, in: controlView, mouseIsUp: mouseIsUp)
    (controlView as? PlaySlider)?.trackingEnded()
  }

  override func drawKnob(_ knobRect: NSRect) {}

  func drawNativeKnob(_ knobRect: NSRect) {
    super.drawKnob(knobRect)
  }

  override func drawBar(inside rect: NSRect, flipped: Bool) {
    guard compactTrack, let slider = controlView as? PlaySlider else {
      super.drawBar(inside: rect, flipped: flipped)
      return
    }
    let radius = PlaybackControlStyle.Timeline.compactBarRadius
    let track = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    track.addClip()
    let fraction = slider.span > 0 ? (slider.doubleValue - slider.minValue) / slider.span : 0
    let x = rect.minX + rect.width * min(max(fraction, 0), 1)
    slider.playedColor.setFill()
    NSRect(x: rect.minX, y: rect.minY, width: x - rect.minX, height: rect.height).fill()
    PlaybackControlStyle.Timeline.compactRemaining.setFill()
    NSRect(x: x, y: rect.minY, width: rect.maxX - x, height: rect.height).fill()
  }
}
