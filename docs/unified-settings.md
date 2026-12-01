# Quick Settings

During playback, Command-comma, a one-second press on the transport, or a secondary click on it toggles Quick Settings inside the on-screen controls. Quick Settings overlays the video viewport independently of the movable playback bar. Opening and closing use the approved SwiftUI bottom-edge move with a 0.3-second smooth animation. The form stays mounted during the closing slide. Reduce Motion and Disable Animations switch the layout immediately. All transport placements use the same video overlay. Command-comma, Escape and Command-W dismiss the expanded controls. Clicking the video outside the controls hides them. When the active player cannot host Quick Settings, the controller uses a resizable native panel.

Audio and subtitle tracks sit on the left with EQ. Video tracks, crop, HDR and picture adjustments sit on the right. The side columns use 24-point edge insets. Narrow windows show one selected section at a time. Only the individual track lists scroll. Hovering a truncated track title scrolls its full text within the row. Leaving the row restores the ellipsis. Shared track rows keep locale codes on one line and progressively blur as they scroll past the header or lower edge. The native vertical lists accept diagonal scrolling without horizontal elasticity. The OSC uses shared SwiftUI glass cards for subtitle, audio and video tracks, timing, crop, HDR, EQ and image adjustments. Quick Settings leaves mpv subtitles at their playback position. The timing card sits above the cue. Two borderless style buttons extend outward from the text. Their layout follows the cue text and font metrics and the buttons share the persisted style action with the fallback panel. The fallback panel provides subtitle style selection. The EQ shows fixed columns of pulsing dots while the playback transport is playing an audio track. Pausing freezes the pattern. Resuming continues from the held phase. Reduce Motion holds the dots still. The Audio card’s Auto Gain button applies a constant boost for the selected track. It uses ReplayGain tags when available or scans a file on a silent decoder for integrated loudness and true peak. The button shows scan progress and reuses the measured gain for that track while the file remains open. Press again to cancel or restore the original gain. The EQ curve edits three groups of the ten-band equalizer and double-click resets a group. HDR and the View menu share one availability check and toggle action for native HDR and supported SDR expansion. The fallback panel retains the segmented Picture, Audio and Subtitles form.

## Owners

- `PlaybackSettingsWindowController.show(for:section:toggle:)` routes commands, binds to the active player and chooses the host. It sends user actions to the player and feeds playback snapshots to the model. [PlaybackSettingsWindowController.swift](../yina/PlaybackSettingsWindowController.swift)
- `SubtitleStyles` owns the persisted subtitle appearance. mpv renders the subtitle.
- `PlaybackSettingsModel` owns the shared editable snapshot. `PlaybackSettingsCards` builds the embedded cards; `PlaybackSettingsView` builds the fallback form with native controls. `PlaybackSettingsPanel` owns fallback window sizing and restoration. [PlaybackSettingsView.swift](../yina/PlaybackSettingsView.swift)
- `OSCFloatingView` limits the playback material to the transport row as the settings expand, leaving the individual cards over the video. `MainWindowController.setQuickSettingsHost` attaches the overlay to the video viewport and keeps the OSC visible. `OSCSettingsExpansion` keeps the form mounted until its SwiftUI removal transition completes and reuses it when opening interrupts a close. [OSCSettingsExpansion.swift](../yina/OSCSettingsExpansion.swift)

The standalone fixture covers section selection, EQ band preservation, panel geometry and appearance. From the checkout, compile and run it in an excluded temporary directory.

```sh
xcrun swiftc -parse-as-library yina/PlaybackSliderThumb.swift yina/PlaybackSettingsView.swift \
  other/tests/playback-settings-smoke.swift -o "$TMPDIR/yina-settings-smoke"
"$TMPDIR/yina-settings-smoke"
```

Compile `yina/OSCSettingsExpansion.swift` with `other/tests/osc-settings-expansion-smoke.swift` to check adaptive sizing, an interrupted close, and reduced-motion dismissal in an unshown AppKit window.
