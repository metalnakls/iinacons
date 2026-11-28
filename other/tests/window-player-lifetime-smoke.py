#!/usr/bin/env python3
"""Run the production screen and Spaces handlers without opening AppKit windows."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "yina/MainWindowController.swift").read_text()


def method(signature):
    start = source.index("  " + signature)
    return source[start:source.index("\n  }", start) + 4]


handlers = method("override func windowDidChangeScreen") + "\n" + method("private func activeSpaceDidChange")
harness = """
import Foundation
enum Event { case windowScreenChanged }
class Events { var count = 0; func emit(_ event: Event) { count += 1 } }
enum State { case playing, paused }
enum TrackType { case video }
struct Track { let isAlbumart = false }
class Info {
  var state = State.playing
  var pausedForCache = false
  func currentTrack(_ type: TrackType) -> Track? { Track() }
}
class Player { let events = Events(); let info = Info(); var isPreparingMedia = false }
class Window { var isVisible = true; var isOnActiveSpace = true }
class Base {
  var refreshes = 0
  func windowDidChangeScreen(_ notification: Notification) { refreshes += 1 }
}
class Controller: Base {
  weak var livePlayer: Player?
  var loaded = true
  enum FS { case fullscreen }
  var fsState = FS.fullscreen
  var window: Window? = Window()
  enum PiP { case notInPIP, inPIP }
  var pipStatus = PiP.notInPIP
  var hasPendingPiPEntry = false
  var wasFullscreenOnActiveSpace = true
  var pipOpenedBySpaceChange = false
  func enterPIP(forSpaceChange: Bool) { pipOpenedBySpaceChange = forSpaceChange; pipStatus = .inPIP }
  func exitPIP() { pipOpenedBySpaceChange = false; pipStatus = .notInPIP }
  func changeSpace(active: Bool) { window!.isOnActiveSpace = active; activeSpaceDidChange() }
HANDLERS
}
let controller = Controller()
var owner: Player? = Player()
controller.livePlayer = owner
let notification = Notification(name: Notification.Name("screen"))
controller.windowDidChangeScreen(notification)
precondition(owner!.events.count == 1 && controller.refreshes == 1)
controller.changeSpace(active: false)
precondition(controller.pipStatus == .inPIP)
owner!.info.state = .paused
controller.changeSpace(active: true)
precondition(controller.pipStatus == .notInPIP)
controller.changeSpace(active: false)
precondition(controller.pipStatus == .notInPIP)
owner = nil
controller.windowDidChangeScreen(notification)
controller.changeSpace(active: true)
precondition(controller.refreshes == 1)
print("PASS: released player ignores screen and Spaces callbacks; paused auto-PiP returns")
"""
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "main.swift"
    path.write_text(harness.replace("HANDLERS", handlers))
    subprocess.run(["xcrun", "swift", "-module-cache-path", str(path.parent / "modules"), str(path)], check=True)
