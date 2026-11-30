import SwiftUI

@MainActor final class OSCSettingsHost {
  let view: NSView
  private let visibility: Visibility
  fileprivate final class Visibility: ObservableObject {
    @Published var expanded = false
  }

  init<Content: View>(_ content: Content) {
    let visibility = Visibility()
    self.visibility = visibility
    let hosting = NSHostingView(rootView: Surface(visibility: visibility, content: content))
    hosting.sizingOptions = []
    hosting.translatesAutoresizingMaskIntoConstraints = false
    view = hosting
  }

  private struct Surface<Content: View>: View {
    @ObservedObject var visibility: Visibility
    let content: Content

    var body: some View {
      ZStack {
        if visibility.expanded { content.transition(.move(edge: .bottom)) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
    }
  }

  fileprivate func present(_ expanded: Bool, animated: Bool, completion: @escaping () -> Void) {
    guard animated else {
      visibility.expanded = expanded
      completion()
      return
    }
    withAnimation(.smooth(duration: 0.3), completionCriteria: .removed) {
      visibility.expanded = expanded
    } completion: { completion() }
  }
}

@MainActor final class OSCSettingsExpansion {
  private(set) var mounted: OSCSettingsHost?
  private(set) var host: OSCSettingsHost?
  private var constraints: [NSLayoutConstraint] = []
  private var generation = 0

  func setHost(_ next: OSCSettingsHost?, in stack: NSStackView, atEnd: Bool, viewport: NSView,
               maximumHeight: CGFloat, animated: Bool, layoutOSC: @escaping () -> Void) {
    guard next != nil || mounted != nil else { return }
    generation += 1
    let transition = generation
    host = next
    if let next {
      if mounted !== next || next.view.superview !== stack {
        uninstall()
        mounted = next
        let view = next.view
        stack.insertArrangedSubview(view, at: atEnd ? stack.arrangedSubviews.count : 0)
        let height = view.heightAnchor.constraint(equalTo: viewport.heightAnchor, multiplier: 0.75)
        height.priority = .dragThatCannotResizeWindow
        constraints = [height, view.heightAnchor.constraint(lessThanOrEqualToConstant: maximumHeight),
                       view.widthAnchor.constraint(equalTo: stack.widthAnchor)]
        NSLayoutConstraint.activate(constraints)
        layoutOSC()
        view.layoutSubtreeIfNeeded()
      }
      next.present(true, animated: animated) {}
    } else {
      mounted?.present(false, animated: animated) { [weak self] in
        guard let self, generation == transition else { return }
        uninstall()
        layoutOSC()
      }
    }
  }

  private func uninstall() {
    NSLayoutConstraint.deactivate(constraints)
    constraints.removeAll()
    if let view = mounted?.view {
      (view.superview as? NSStackView)?.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    mounted = nil
  }
}
