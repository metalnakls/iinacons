import AppKit

// Only the media engine, app preferences and named asset catalog are outside this fixture.
enum Preference {
  enum Key { case showChapterPos, disableAnimations, oscDissolveAppearDuration, oscDissolveDisappearDuration, oscDissolveBlurRadius }
  static func bool(for key: Key) -> Bool { key == .showChapterPos }
  static func float(for key: Key) -> Float { 0 }
}
typealias PK = Preference.Key
extension NSColor {
  static var mainSliderBarLeft: NSColor { .labelColor }
  static var mainSliderLoopKnob: NSColor { .systemGray }
  static func hdrWhite(intensity: CGFloat, headroom: CGFloat) -> NSColor {
    OSCExtendedDynamicRange.color(.white, headroom: OSCExtendedDynamicRange.luminance(intensity: intensity, headroom: headroom))
  }
}
extension Comparable { func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) } }
extension Notification.Name { static let yinaPlaySliderLoopKnobChanged = Self("loop") }
struct MediaTime { let second: Double }
struct Chapter { let time: MediaTime }
final class Info { let videoDuration: MediaTime? = .init(second: 100); var chapters: [Chapter] = [] }
final class LiveText { func clearAnalysis() {} }
@MainActor final class PlayerCore {
  enum Hold { case slider }
  let info = Info()
  let liveText = LiveText()
  let thumbnailPeekView = NSView()
  var mainWindow: PlayerCore { self }
  var holds: [Bool] = []
  func setScrubbing(_ hold: Hold, active: Bool) { holds.append(active) }
}
final class PlayerWindowController: NSWindowController { let player = PlayerCore() }

@main private struct TimelineTest {
  @MainActor static func main() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 60),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    let controller = PlayerWindowController(window: window)
    let slider = PlaySlider(frame: NSRect(x: 8, y: 10, width: 200, height: 26))
    window.contentView!.addSubview(slider)
    window.appearance = NSAppearance(named: .darkAqua)
    slider.minValue = 10
    slider.maxValue = 110
    func thumb() -> NSView { slider.subviews.first { String(describing: type(of: $0)) == "ScrubbingThumb" }! }
    func snapshot() -> NSBitmapImageRep {
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.035))
      slider.layoutSubtreeIfNeeded()
      let rep = slider.bitmapImageRepForCachingDisplay(in: slider.bounds)!
      slider.cacheDisplay(in: slider.bounds, to: rep)
      return rep
    }
    func intensity(_ bitmap: NSBitmapImageRep, x: CGFloat, y: CGFloat) -> CGFloat {
      let scale = CGFloat(bitmap.pixelsWide) / slider.bounds.width
      let c = bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))!.usingColorSpace(.extendedSRGB)!
      return c.redComponent * c.alphaComponent
    }
    for floating in [true, false] {
      slider.setQuickTimeStyle(floating)
      for headroom: CGFloat in [1, 4] {
        slider.extendedDynamicRangeHeadroom = headroom
        slider.doubleValue = 35
        let early = snapshot()
        slider.doubleValue = 85
        let late = snapshot()
        let bar = slider.sliderCell.barRect(flipped: slider.isFlipped)
        precondition(thumb().alphaValue == 0 && !slider.isTrackingPlaybackThumb)
        precondition(intensity(early, x: bar.midX, y: bar.midY) < intensity(late, x: bar.midX, y: bar.midY),
                     "Elapsed playback must advance the fill while the thumb is absent")
        precondition(intensity(late, x: bar.midX, y: bar.minY - 3) == 0, "Idle track drew a thumb or a bezel")
        // Exercise the same tracking selectors registered for down, move and up/cancel.
        slider.perform(NSSelectorFromString("trackingBegan"))
        precondition(thumb().alphaValue == 0 && slider.isTrackingPlaybackThumb, "A simple press exposed the thumb")
        slider.perform(NSSelectorFromString("trackingMoved"))
        let thumb = thumb()
        precondition(thumb.alphaValue == 1 && !(thumb is NSGlassEffectView))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        let dragging = snapshot()
        let knob = slider.sliderCell.knobRect(flipped: slider.isFlipped)
        let sampleY = knob.midY + knob.height * 0.3
        precondition(intensity(dragging, x: knob.midX, y: sampleY) > intensity(late, x: knob.midX, y: sampleY),
                     "Dragging must render the native thumb above the track")
        precondition(thumb.hitTest(NSPoint(x: thumb.bounds.midX, y: thumb.bounds.midY)) == nil)
        let initial = slider.sliderCell.knobRect(flipped: slider.isFlipped)
        slider.doubleValue = 60
        slider.perform(NSSelectorFromString("updateThumbGeometry"))
        precondition(slider.sliderCell.knobRect(flipped: slider.isFlipped) != initial)
        slider.perform(NSSelectorFromString("trackingEnded"))
        precondition(thumb.alphaValue == 0 && !slider.isTrackingPlaybackThumb && controller.player.holds.suffix(2) == [true, false])
      }
    }
    final class SeekAction: NSObject {
      var values: [Double] = []
      @MainActor @objc func seek(_ slider: NSSlider) { values.append(slider.doubleValue) }
    }
    let receiver = SeekAction()
    slider.target = receiver
    slider.action = #selector(SeekAction.seek(_:))
    let cell = slider.sliderCell
    let start = NSPoint(x: cell.knobRect(flipped: slider.isFlipped).midX, y: slider.bounds.midY)
    let end = NSPoint(x: start.x + 20, y: start.y)
    let accepted = cell.startTracking(at: start, in: slider)
    let continued = cell.continueTracking(last: start, current: end, in: slider)
    precondition(accepted && continued && thumb().alphaValue == 1, "Native cell input did not reveal the thumb")
    precondition(slider.sendAction(slider.action, to: slider.target) && receiver.values.last == slider.doubleValue)
    cell.stopTracking(last: start, current: end, in: slider, mouseIsUp: true)
    precondition(thumb().alphaValue == 0 && !slider.isTrackingPlaybackThumb)
    // Losing the host during a drag releases the transport hold once.
    slider.perform(NSSelectorFromString("trackingBegan"))
    slider.perform(NSSelectorFromString("trackingMoved"))
    slider.removeFromSuperview()
    precondition(thumb().alphaValue == 0 && controller.player.holds.suffix(2) == [true, false])
    precondition(!window.isVisible)
    print("PASS: idle fill, press/drag/release, native thumb and geometry, both layouts, SDR/HDR, host removal")
  }
}
