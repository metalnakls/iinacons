import AppKit

/// Keeps the settings form at its adaptive height while the OSC reveals or conceals it.
@MainActor final class OSCSettingsExpansion {
  private final class Clip: NSView {
    var acceptsInput = false
    override func hitTest(_ point: NSPoint) -> NSView? { acceptsInput ? super.hitTest(point) : nil }
  }

  private let clip = Clip()
  private lazy var collapsed = clip.heightAnchor.constraint(equalToConstant: 0)
  private var expanded: NSLayoutConstraint?
  private var constraints: [NSLayoutConstraint] = []
  private var mounted: NSView?
  private(set) var host: NSView?
  private var generation = 0

  init() {
    clip.translatesAutoresizingMaskIntoConstraints = false
    clip.clipsToBounds = true
    clip.wantsLayer = true
  }

  func setHost(_ next: NSView?, in stack: NSStackView, atEnd: Bool, viewport: NSView,
               maximumHeight: CGFloat, duration: TimeInterval,
               resizeOSC: (Bool) -> Void, layoutOSC: () -> Void) {
    guard next != nil || mounted != nil else { return }
    layoutOSC()
    generation += 1
    let transition = generation
    let opening = next != nil
    if let next, next !== mounted || clip.superview !== stack {
      let wasExpanded = expanded?.isActive == true
      uninstall()
      stack.insertArrangedSubview(clip, at: atEnd ? stack.arrangedSubviews.count : 0)
      clip.addSubview(next)
      next.wantsLayer = true
      next.translatesAutoresizingMaskIntoConstraints = false
      let height = next.heightAnchor.constraint(equalTo: viewport.heightAnchor, multiplier: 0.75)
      height.priority = .dragThatCannotResizeWindow
      constraints = [height, next.heightAnchor.constraint(lessThanOrEqualToConstant: maximumHeight),
                     clip.widthAnchor.constraint(equalTo: stack.widthAnchor),
                     next.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
                     next.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
                     next.bottomAnchor.constraint(equalTo: clip.bottomAnchor)]
      NSLayoutConstraint.activate(constraints)
      expanded = clip.heightAnchor.constraint(equalTo: next.heightAnchor)
      collapsed.isActive = !wasExpanded
      expanded?.isActive = wasExpanded
      mounted = next
      layoutOSC()
    }
    host = next
    clip.acceptsInput = opening
    let apply = {
      let old = opening ? self.collapsed : self.expanded
      let new = opening ? self.expanded : self.collapsed
      old?.isActive = false
      new?.isActive = true
    }
    let finish = { @MainActor [weak self] in
      guard let self, transition == generation, !opening else { return }
      uninstall()
    }
    guard duration > 0 else {
      mounted?.layer?.removeAnimation(forKey: "settingsSlide")
      mounted?.layer?.setValue(0, forKeyPath: "transform.translation.y")
      apply()
      resizeOSC(opening)
      layoutOSC()
      finish()
      return
    }
    // Move the entire settings surface from the transport edge, preserving its
    // internal layout instead of revealing it from the top.
    if let layer = mounted?.layer {
      let current = (layer.presentation()?.value(forKeyPath: "transform.translation.y") as? NSNumber)?.doubleValue
      let from = current ?? (opening ? -Double(mounted?.bounds.height ?? 0) : 0)
      let to = opening ? 0.0 : -Double(mounted?.bounds.height ?? 0)
      layer.removeAnimation(forKey: "settingsSlide")
      layer.setValue(to, forKeyPath: "transform.translation.y")
      let slide = CABasicAnimation(keyPath: "transform.translation.y")
      slide.fromValue = from
      slide.toValue = to
      slide.duration = duration
      slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      layer.add(slide, forKey: "settingsSlide")
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.allowsImplicitAnimation = true
      apply()
      resizeOSC(opening)
      layoutOSC()
    } completionHandler: { DispatchQueue.main.async { finish() } }
  }

  private func uninstall() {
    expanded?.isActive = false
    expanded = nil
    collapsed.isActive = false
    NSLayoutConstraint.deactivate(constraints)
    constraints.removeAll()
    mounted?.removeFromSuperview()
    mounted = nil
    if let stack = clip.superview as? NSStackView { stack.removeArrangedSubview(clip) }
    clip.removeFromSuperview()
  }
}
