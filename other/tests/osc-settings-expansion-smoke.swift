// Compile with yina/OSCSettingsExpansion.swift.
import AppKit

@main struct SettingsExpansionTest {
  @MainActor static func main() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    let root = window.contentView!
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 0
    stack.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(stack)
    let row = NSView()
    stack.addArrangedSubview(row)
    let width = stack.widthAnchor.constraint(equalToConstant: 460)
    NSLayoutConstraint.activate([width, stack.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      stack.bottomAnchor.constraint(equalTo: root.bottomAnchor), row.widthAnchor.constraint(equalTo: stack.widthAnchor),
      row.heightAnchor.constraint(equalToConstant: 40)])
    let expansion = OSCSettingsExpansion()
    func set(_ host: NSView?, duration: Double) {
      expansion.setHost(host, in: stack, atEnd: false, viewport: root, maximumHeight: 600, duration: duration) {
        width.constant = $0 ? 600 : 460
      } layoutOSC: { root.layoutSubtreeIfNeeded() }
    }
    func settle() {
      CATransaction.flush()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
    }
    let a = NSView(), b = NSView()
    set(a, duration: 0)
    precondition(expansion.host === a && a.frame.height == 375 && a.frame.width == 600)
    let resting = row.convert(.zero, to: root).y
    set(nil, duration: 0.14)
    precondition(a.frame.height == 375 && a.frame.maxY == a.superview!.bounds.maxY,
                 "Closing must slide the full-height form with the clip edge")
    precondition(a.superview?.alphaValue == 1, "Settings must not fade while closing")
    precondition(expansion.host == nil && a.superview != nil, "Closing removed the form before its transition")
    set(a, duration: 0.15)
    settle()
    precondition(expansion.host === a && a.frame.height == 375 && stack.arrangedSubviews.count == 2)
    set(nil, duration: 0.14)
    set(b, duration: 0.15)
    settle()
    precondition(expansion.host === b && a.superview == nil && b.superview != nil && stack.arrangedSubviews.count == 2)
    precondition(row.convert(.zero, to: root).y == resting && row.frame.width == 600)
    window.setContentSize(NSSize(width: 800, height: 360))
    root.layoutSubtreeIfNeeded()
    precondition(b.frame.height == 270)
    set(nil, duration: 0.14)
    settle()
    precondition(expansion.host == nil && b.superview == nil && stack.arrangedSubviews == [row])
    precondition(row.frame.width == 460 && row.convert(.zero, to: root).y == resting)
    set(a, duration: 0)
    set(nil, duration: 0)
    precondition(a.superview == nil && !window.isVisible)
    print("PASS: stable playback row, adaptive expansion, animated close, interrupted reopen and reduced-motion collapse")
  }
}
