#!/usr/bin/env python3
"""Exercise production spinner states using native AppKit labels and progress control."""
from pathlib import Path
import subprocess
import tempfile
repo=Path(__file__).resolve().parents[2]
s=(repo/'yina/BufferIndicatorView.swift').read_text()
def method(signature, source=s):
 a=source.index('  '+signature); return source[a:source.index('\n  }',a)+4]
controller=(repo/'yina/MainWindowController.swift').read_text()
fixture=r'''
import Cocoa
enum Preference {
 enum Key { case showBufferingThrobber, showSeekingThrobber, disableAnimations }
 static var enabled = false
 static func bool(for key: Key) -> Bool { enabled }
}
struct FloatingPointByteCountFormatter { static func string(fromByteCount: Int, countStyle: ByteCountFormatter.CountStyle = .file) -> String { "0" } }
final class Info {
 var isNetworkResource=false, pausedForCache=false, isSeeking=false
 var isRemotePlayback: Bool { isNetworkResource }
 var cacheUsed=0, cacheSpeed=0, bufferingState=0
}
final class Player { let info=Info(); var isWaitingForRemoteMedia=false, isWaitingForPlayback=false }
final class MainWindow { var loaded=true }
final class Indicator: NSView {
 let player=Player(), mainWindow=MainWindow()
 let progressIndicator=NSProgressIndicator(), progressLabel=NSTextField(labelWithString:""), detailLabel=NSTextField(labelWithString:"")
// METHODS
}
@MainActor final class SeekControls {
 let bufferIndicatorView = Indicator()
 var player: Player { bufferIndicatorView.player }
 let playButton: NSButton = PlaybackButton(image: NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)!, target: nil, action: nil)
 var visible = false, timer = true
 func showUI() { visible = true }
 func destroyTimer() { timer = false }
 func updateTimer() { timer = true }
 // SEEK_METHODS
}
@main struct IndicatorTest {
 @MainActor static func main() {
  _ = NSApplication.shared
  let view=Indicator()
  view.progressIndicator.style = .spinning
  view.addSubview(view.progressIndicator)
  view.updateNetworkState()
  precondition(view.isHidden)
  view.player.isWaitingForPlayback=true
  view.updateNetworkState()
  precondition(!view.isHidden && view.detailLabel.isHidden && !view.progressLabel.stringValue.isEmpty)
  view.player.isWaitingForRemoteMedia=true
  view.update()
  precondition(!view.isHidden && !view.detailLabel.isHidden)
  view.player.isWaitingForPlayback=false; view.player.isWaitingForRemoteMedia=false
  view.updateNetworkState()
  precondition(view.isHidden, "Ready/paused playback must clear the waiting overlay")
  Preference.enabled=true; view.player.info.pausedForCache=true
  view.updateNetworkState(); precondition(!view.isHidden)
  view.player.info.isSeeking=true
  view.updateNetworkState(); precondition(view.isHidden, "Cache updates during a seek must leave the center clear")
  view.player.info.pausedForCache=false
  view.update(); precondition(view.isHidden)
  view.player.info.isSeeking=false
  view.updateNetworkState(); precondition(view.isHidden)
  let controls = SeekControls()
  let button = controls.playButton as! PlaybackButton
  button.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
  button.imagePosition = .imageOnly
  button.widthAnchor.constraint(equalToConstant: 24).isActive = true
  button.heightAnchor.constraint(equalToConstant: 24).isActive = true
  let timeline = NSSlider()
  let time = NSTextField(labelWithString: "1:52:36")
  let stack = NSStackView(views: [button, timeline, time])
  stack.orientation = .horizontal
  stack.frame = NSRect(x: 0, y: 0, width: 460, height: 44)
  func frames() -> [NSRect] {
    stack.layoutSubtreeIfNeeded()
    return stack.arrangedSubviews.map(\.frame)
  }
  for floating in [true, false] {
    button.setQuickTimeStyle(floating)
    let before = frames()
    precondition(before.allSatisfy { $0.width > 0 && $0.height > 0 })
    controls.player.info.isSeeking = true
    controls.seekStateDidChange()
    precondition(button.title.isEmpty, "Unexpected title under spinner")
    precondition(button.imagePosition == .noImage && controls.visible && !controls.timer)
    let spinner = button.subviews.compactMap { $0 as? NSProgressIndicator }.first!
    precondition(frames() == before && !spinner.isHidden && spinner.hitTest(.zero) == nil)
    precondition(abs(spinner.frame.midX - button.bounds.midX) < 1 && abs(spinner.frame.midY - button.bounds.midY) < 1)
    let pause = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: nil)
    button.image = pause
    button.setQuickTimeStyle(floating)
    precondition(button.imagePosition == .noImage && frames() == before)
    controls.player.info.isSeeking = false
    controls.seekStateDidChange()
    precondition(frames() == before, "Transport shifted after seeking")
    precondition(!spinner.isDisplayedWhenStopped, "The native indicator must disappear when stopped")
    precondition(button.imagePosition == .imageOnly && controls.timer, "Glyph or timeout did not return")
    precondition(button.image?.tiffRepresentation == pause?.tiffRepresentation, "Stale Play glyph replaced Pause")
  }
  Preference.enabled = false
  controls.player.info.isSeeking = true
  controls.seekStateDidChange()
  precondition(button.imagePosition == .imageOnly && !controls.timer)
  print("PASS: stalled Play, reconnect, ready, ordinary cache and seek spinner states")
 }
}
'''.replace('// METHODS',method('func update() {')+'\n'+method('func updateNetworkState() {'))
fixture=fixture.replace('// SEEK_METHODS', method('func seekStateDidChange()', controller)+'\n'+method('private func updateSeekSpinner()', controller))
with tempfile.TemporaryDirectory(prefix='yina-buffer-state-') as d:
 p=Path(d); (p/'test.swift').write_text(fixture)
 buttons=(repo/'yina/OSCFloatingView.swift').read_text().split('private final class OSCFloatingContentView:')[0]
 (p/'Buttons.swift').write_text('import Cocoa\n'+buttons)
 subprocess.run(['xcrun','swiftc','-parse-as-library','-module-cache-path',str(p/'modules'),str(p/'test.swift'),str(p/'Buttons.swift'),str(repo/'yina/OSCExtendedDynamicRange.swift'),'-o',str(p/'test')],check=True)
 subprocess.run([str(p/'test')],check=True,timeout=10)
