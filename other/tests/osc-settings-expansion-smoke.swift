// Compile with yina/OSCSettingsExpansion.swift.
import SwiftUI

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
    func set(_ host: OSCSettingsHost?, duration: Double) {
      expansion.setHost(host, in: root, animated: duration > 0) { root.layoutSubtreeIfNeeded() }
    }
    func settle() {
      CATransaction.flush()
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
    }
    let a = OSCSettingsHost { expanded in if expanded { Text("Settings").transition(.move(edge: .leading)) } }, b = OSCSettingsHost { expanded in if expanded { Text("Settings").transition(.move(edge: .leading)) } }
    set(a, duration: 0)
    precondition(expansion.host === a && a.view.frame == root.bounds)
    let resting = row.convert(.zero, to: root).y
    set(nil, duration: 0.14)
    precondition(expansion.host == nil && row.frame.width == 460)
    set(a, duration: 0.15)
    settle()
    precondition(expansion.host === a && a.view.frame == root.bounds && stack.arrangedSubviews == [row])
    set(nil, duration: 0.14)
    set(b, duration: 0.15)
    settle()
    precondition(expansion.host === b && a.view.superview == nil && b.view.superview != nil && stack.arrangedSubviews == [row])
    precondition(row.convert(.zero, to: root).y == resting && row.frame.width == 460)
    window.setContentSize(NSSize(width: 800, height: 360))
    root.layoutSubtreeIfNeeded()
    precondition(b.view.frame == root.bounds)
    set(nil, duration: 0.14)
    settle()
    precondition(expansion.host == nil && b.view.superview == nil && stack.arrangedSubviews == [row])
    precondition(row.frame.width == 460 && row.convert(.zero, to: root).y == resting)
    set(a, duration: 0)
    set(nil, duration: 0)
    precondition(a.view.superview == nil && !window.isVisible)
    print("PASS: stable playback row, adaptive expansion, animated close, interrupted reopen and reduced-motion collapse")
  }
}
