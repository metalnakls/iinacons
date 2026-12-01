import AppKit
import SwiftUI

final class AboutWindowController: NSWindowController {
  convenience init() { self.init(iconBundle: .main) }

  convenience init(iconBundle: Bundle) {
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
    let name = iconBundle.object(forInfoDictionaryKey: "CFBundleIconName") as? String ?? "AppIcon"
    let source = iconBundle.image(forResource: name) ?? NSApp.applicationIconImage!
    var rect = CGRect(x: 0, y: 0, width: 512, height: 512)
    let artwork = source.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    let icon = artwork.map { NSImage(cgImage: $0, size: NSSize(width: 256, height: 256)) } ?? source
    let content = NSHostingView(rootView: AboutWindowView(icon: icon, version: InfoDictionary.shared.version.0))
    content.safeAreaRegions = []
    glass.contentView = content
    window.contentView = glass
    window.center()
    self.init(window: window)
  }
}

private struct AboutWindowView: View {
  let icon: NSImage
  let version: String

  var body: some View {
    VStack(spacing: 0) {
      Image(nsImage: icon)
        .resizable().interpolation(.high).scaledToFit().frame(width: 92, height: 92)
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
