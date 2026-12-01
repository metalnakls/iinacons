import SwiftUI

@MainActor final class OSCSettingsHost {
  let view: NSView
  private let visibility: Visibility
  fileprivate final class Visibility: ObservableObject {
    @Published var expanded = false
  }

  init<Content: View>(@ViewBuilder content: @escaping (Bool) -> Content) {
    let visibility = Visibility()
    self.visibility = visibility
    let hosting = NSHostingView(rootView: Surface(visibility: visibility, content: content))
    hosting.sizingOptions = []
    hosting.safeAreaRegions = []
    hosting.translatesAutoresizingMaskIntoConstraints = false
    view = hosting
  }

  private struct Surface<Content: View>: View {
    @ObservedObject var visibility: Visibility
    let content: (Bool) -> Content

    var body: some View {
      content(visibility.expanded)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .clipped()
      .allowsHitTesting(visibility.expanded)
    }
  }

  fileprivate func present(_ expanded: Bool, animated: Bool, completion: @escaping () -> Void) {
    guard animated else {
      visibility.expanded = expanded
      completion()
      return
    }
    withAnimation(expanded ? .easeInOut(duration: 0.46) : .smooth(duration: 0.3), completionCriteria: .removed) {
      visibility.expanded = expanded
    } completion: { completion() }
  }
}

@MainActor final class OSCSettingsExpansion {
  /// Keep the shorter side at 620 points unless the current display cannot fit that aspect ratio.
  static func minimumFrame(for size: CGSize, available: CGSize) -> CGSize {
    guard min(size.width, size.height, available.width, available.height) > 0 else { return .zero }
    let factor = min(620 / min(size.width, size.height), available.width / size.width, available.height / size.height)
    return CGSize(width: size.width * factor, height: size.height * factor)
  }

  private(set) var mounted: OSCSettingsHost?
  private(set) var host: OSCSettingsHost?
  private var constraints: [NSLayoutConstraint] = []
  private var generation = 0

  func setHost(_ next: OSCSettingsHost?, in viewport: NSView, animated: Bool,
               layoutOSC: @escaping () -> Void) {
    guard next != nil || mounted != nil else { return }
    generation += 1
    let transition = generation
    host = next
    if let next {
      if mounted !== next || next.view.superview !== viewport {
        uninstall()
        mounted = next
        let view = next.view
        viewport.addSubview(view)
        constraints = [view.leadingAnchor.constraint(equalTo: viewport.leadingAnchor),
                       view.trailingAnchor.constraint(equalTo: viewport.trailingAnchor),
                       view.topAnchor.constraint(equalTo: viewport.topAnchor),
                       view.bottomAnchor.constraint(equalTo: viewport.bottomAnchor)]
        NSLayoutConstraint.activate(constraints)
        layoutOSC()
        view.layoutSubtreeIfNeeded()
        if animated {
          // Commit the laid-out offscreen cards before starting the opening clock.
          CATransaction.begin()
          CATransaction.setCompletionBlock { [weak self, weak next] in
            DispatchQueue.main.async {
              guard let self, let next, self.generation == transition, self.host === next else { return }
              next.present(true, animated: true) {}
            }
          }
          view.displayIfNeeded()
          CATransaction.commit()
          return
        }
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
      view.removeFromSuperview()
    }
    mounted = nil
  }
}
