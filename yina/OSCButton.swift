import AppKit

/// Button used by the floating OSC so AppKit keeps the native tracking path active.
class OSCButton: NSButton {
  private var originalImageScaling: NSImageScaling?
  private var originalImagePosition: NSControl.ImagePosition?
  private var originalBezelStyle: NSButton.BezelStyle?
  private var originalIsBordered: Bool?
  private var originalContentTintColor: NSColor?
  private var originalConstraintSizes: [ObjectIdentifier: CGFloat] = [:]
  private var usesQuickTimeStyle = false
  var extendedDynamicRangeHeadroom: CGFloat = 1 {
    didSet {
      if usesQuickTimeStyle {
        contentTintColor = PlaybackControlStyle.foreground(headroom: extendedDynamicRangeHeadroom)
      }
      needsDisplay = true
    }
  }
  private var isPressed = false
  @objc dynamic private var visualScale: CGFloat = 1 {
    didSet { needsDisplay = true }
  }

  override class func defaultAnimation(forKey key: NSAnimatablePropertyKey) -> Any? {
    if key == "visualScale" {
      return CABasicAnimation()
    }
    return super.defaultAnimation(forKey: key)
  }

  func setQuickTimeStyle(_ enabled: Bool) {
    if originalImageScaling == nil {
      originalImageScaling = imageScaling
      originalImagePosition = imagePosition
      originalBezelStyle = bezelStyle
      originalIsBordered = isBordered
      originalContentTintColor = contentTintColor
    }

    usesQuickTimeStyle = enabled
    if enabled {
      imagePosition = .imageOnly
      imageScaling = .scaleProportionallyDown
      bezelStyle = .shadowlessSquare
      isBordered = false
      contentTintColor = PlaybackControlStyle.foreground(headroom: extendedDynamicRangeHeadroom)
    } else {
      imagePosition = originalImagePosition!
      imageScaling = originalImageScaling!
      bezelStyle = originalBezelStyle!
      isBordered = originalIsBordered!
      contentTintColor = originalContentTintColor
      setPressed(false)
    }

    for constraint in constraints where (constraint.firstItem as? NSButton) === self {
      guard constraint.secondItem == nil,
            constraint.firstAttribute == .width || constraint.firstAttribute == .height else { continue }
      let key = ObjectIdentifier(constraint)
      if originalConstraintSizes[key] == nil {
        originalConstraintSizes[key] = constraint.constant
      }
      constraint.constant = enabled ? PlaybackControlStyle.floatingArrowSide : originalConstraintSizes[key]!
    }
  }

  override func mouseDown(with event: NSEvent) {
    if usesQuickTimeStyle {
      setPressed(true)
      super.mouseDown(with: event)
      setPressed(false)
      return
    }
    super.mouseDown(with: event)
  }

  override func draw(_ dirtyRect: NSRect) {
    guard usesQuickTimeStyle else {
      super.draw(dirtyRect)
      return
    }
    NSGraphicsContext.saveGraphicsState()
    if visualScale != 1 {
      let transform = NSAffineTransform()
      transform.translateX(by: bounds.midX, yBy: bounds.midY)
      transform.scale(by: visualScale)
      transform.translateX(by: -bounds.midX, yBy: -bounds.midY)
      transform.concat()
    }
    if imagePosition != .noImage, extendedDynamicRangeHeadroom > 1, let image {
      drawExtendedDynamicRangeImage(image)
    } else {
      super.draw(dirtyRect)
    }
    NSGraphicsContext.restoreGraphicsState()
  }

  private func drawExtendedDynamicRangeImage(_ image: NSImage) {
    let imageSize = image.size
    guard imageSize.width > 0, imageSize.height > 0 else { return }
    let scale = min(1, bounds.width / imageSize.width, bounds.height / imageSize.height)
    let drawSize = NSSize(width: imageSize.width * scale, height: imageSize.height * scale)
    let imageRect = NSRect(x: bounds.midX - drawSize.width / 2,
                           y: bounds.midY - drawSize.height / 2,
                           width: drawSize.width, height: drawSize.height)
    guard !imageRect.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
    NSGraphicsContext.saveGraphicsState()
    // Isolate the symbol alpha so sourceAtop never paints the glass background.
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    image.draw(in: imageRect, from: .zero, operation: .sourceOver, fraction: 1,
               respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    PlaybackControlStyle.foreground(headroom: extendedDynamicRangeHeadroom).setFill()
    imageRect.fill(using: .sourceAtop)
    context.endTransparencyLayer()
    NSGraphicsContext.restoreGraphicsState()
  }

  private func setPressed(_ pressed: Bool) {
    guard isPressed != pressed else { return }
    isPressed = pressed
    highlight(pressed)
    let scale: CGFloat = pressed ? PlaybackControlStyle.TransportPress.scale : 1
    guard !Preference.bool(for: .disableAnimations), !AccessibilityPreferences.motionReductionEnabled else {
      visualScale = scale
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = PlaybackControlStyle.TransportPress.duration(pressed: pressed)
      context.timingFunction = PlaybackControlStyle.TransportPress.timing(pressed: pressed)
      animator().visualScale = scale
    }
  }
}
