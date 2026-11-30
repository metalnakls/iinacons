//
//  BufferIndicatorView.swift
//  yina
//
//  Created by Yuze Jiang on 2026/05/27.
//  Copyright © 2026 lhc. All rights reserved.
//


class BufferIndicatorView: TranslucentView {
  var progressIndicator: NSProgressIndicator!
  var progressLabel: NSTextField!
  var detailLabel: NSTextField!

  weak var mainWindow: MainWindowController!
  weak var player: PlayerCore!

  init(mainWindow: MainWindowController) {
    self.mainWindow = mainWindow
    self.player = mainWindow.player

    self.progressIndicator = NSProgressIndicator()
    progressIndicator.style = .spinning
    progressIndicator.startAnimation(nil)

    self.progressLabel = NSTextField(labelWithString: "")

    self.detailLabel = NSTextField(labelWithString: "")
    detailLabel.isHidden = true

    super.init(padding: (16, 8), contentPlacement: .aboveMaterial)

    let stackView = NSStackView(views: [progressIndicator, progressLabel, detailLabel])
    stackView.translatesAutoresizingMaskIntoConstraints = false
    stackView.orientation = .vertical
    stackView.alignment = .centerX
    stackView.spacing = 4
    stackView.size(width: 150)

    let container = NSView()
    container.addSubview(stackView)
    stackView.padding(.all(4))
    setContent(container)
  }

  override func setContentExtendedDynamicRange(_ enabled: Bool, headroom: CGFloat) {
    super.setContentExtendedDynamicRange(enabled, headroom: headroom)
    progressLabel?.textColor = OSCExtendedDynamicRange.color(.labelColor, headroom: enabled ? headroom : 1)
    detailLabel?.textColor = OSCExtendedDynamicRange.color(.secondaryLabelColor, headroom: enabled ? headroom : 1)
  }

  @MainActor required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // Hidden Liquid Glass spinners can limit native fullscreen frame pacing (IINA #6495).
  override func viewDidHide() {
    super.viewDidHide()
    progressIndicator.stopAnimation(nil)
  }

  override func viewDidUnhide() {
    super.viewDidUnhide()
    progressIndicator.startAnimation(nil)
  }

  func update() {
    guard mainWindow.loaded else { return }
    if player.info.isSeeking || player.isWaitingForRemoteMedia || player.isWaitingForPlayback {
      updateNetworkState()
      return
    }

    if player.info.isRemotePlayback {
      isHidden = false
      progressLabel.stringValue = NSLocalizedString("main.opening_stream", comment:"Opening stream…")
      detailLabel.isHidden = true
    } else {
      isHidden = true
    }
  }

  func updateNetworkState() {
    if player.info.isSeeking {
      isHidden = true
      return
    }
    if player.isWaitingForRemoteMedia {
      progressLabel.stringValue = NSLocalizedString("main.reconnecting", comment: "Reconnecting…")
      detailLabel.stringValue = NSLocalizedString("main.reconnecting_paused", comment: "Playback paused")
      detailLabel.isHidden = false
      isHidden = false
      return
    }
    if player.isWaitingForPlayback {
      progressLabel.stringValue = NSLocalizedString("main.resuming", comment: "Resuming…")
      detailLabel.isHidden = true
      isHidden = false
      return
    }
    guard player.info.pausedForCache && Preference.bool(for: .showBufferingThrobber) else {
      isHidden = true
      return
    }
    let usedStr = FloatingPointByteCountFormatter.string(fromByteCount: player.info.cacheUsed,
                                                         countStyle: .binary)
    let speedStr = FloatingPointByteCountFormatter.string(fromByteCount: player.info.cacheSpeed)
    progressLabel.stringValue = String(format:
      NSLocalizedString("main.buffering_indicator", comment: "Buffering… %d%%"), player.info.bufferingState)
    detailLabel.stringValue = "\(usedStr)B (\(speedStr)B/s)"
    detailLabel.isHidden = false
    isHidden = false
  }

}
