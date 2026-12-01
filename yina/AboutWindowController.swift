import AppKit
import SwiftUI

final class AboutWindowController: NSWindowController {
  convenience init() {
    let window = CommonWindow(contentRect: NSRect(x: 0, y: 0, width: 292, height: 260),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false, usesUnifiedToolbar: true)
    window.title = NSLocalizedString("F0z-JX-Cv5.title", tableName: "AboutWindowController", value: "About", comment: "")
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.toolbarStyle = .unified
    window.toolbar = NSToolbar(identifier: "YINAAbout")
    window.standardWindowButton(.miniaturizeButton)?.isHidden = true
    window.standardWindowButton(.zoomButton)?.isHidden = true
    window.isOpaque = false
    window.backgroundColor = .clear
    window.isMovableByWindowBackground = true

    let glass = NSGlassEffectView()
    glass.style = .regular
    glass.cornerRadius = 24
    let content = NSHostingView(rootView: AboutWindowView(version: InfoDictionary.shared.version.0))
    content.safeAreaRegions = []
    glass.contentView = content
    window.contentView = glass
    window.center()
    self.init(window: window)
  }
}

private struct AboutWindowView: View {
  let version: String

  var body: some View {
    VStack(spacing: 0) {
      AboutIcon().frame(width: 92, height: 92)
        .accessibilityHidden(true)
      Text("yina").font(.system(size: 28, weight: .semibold)).padding(.top, 8)
      Text(verbatim: version).font(.subheadline).foregroundStyle(.secondary).padding(.top, 3)
      Link("GitHub", destination: URL(string: AppData.githubLink)!)
        .font(.subheadline).padding(.top, 18)
    }
    .padding(.top, 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

private struct AboutIcon: NSViewRepresentable {
  final class IconView: NSImageView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      refreshIcon()
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      refreshIcon()
    }

    func refreshIcon() {
      let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      image = Bundle.main.image(forResource: dark ? "AboutIcon-Dark" : "AboutIcon-Default")
    }
  }

  func makeNSView(context: Context) -> IconView {
    let view = IconView()
    view.imageScaling = .scaleProportionallyUpOrDown
    view.setAccessibilityElement(false)
    view.refreshIcon()
    return view
  }

  func updateNSView(_ view: IconView, context: Context) {}
}
