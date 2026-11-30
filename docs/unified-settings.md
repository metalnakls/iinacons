# Quick Settings

During playback, Command-comma, a one-second press on the transport, or a secondary click on it toggles Quick Settings inside the on-screen controls. The floating OSC widens and keeps its playback row beneath the settings. Opening and closing use the OSC’s shared visibility timing. The form stays mounted during the closing slide. Reduce Motion and Disable Animations switch the layout immediately. The top and bottom layouts host the same settings view in their existing stacks. Command-comma, Escape and Command-W dismiss the expanded controls. When the active player cannot host Quick Settings, the controller uses a resizable native panel.

The embedded OSC uses a 600-point preferred width and fits the full card grid above the transport at the available height. Only the individual track lists scroll. Shared track rows keep locale codes on one line and progressively blur as they scroll past the header or lower edge. The native vertical lists accept diagonal scrolling without horizontal elasticity. The OSC uses shared SwiftUI glass cards for subtitle, audio and video tracks, timing, crop, HDR, EQ and image adjustments. The subtitle row animates mpv text with a temporary margin offset and falls back to sample text during gaps; the prior offset is restored on close and rapid reopening reverses the movement; its arrows immediately apply the persisted style. The EQ background plots recent RMS levels from decoded playback audio. The settings controller requests a labeled mpv astats filter while the embedded controls have an audio track and passthrough is disabled. Closing releases the filter. The EQ curve edits three groups of the ten-band equalizer and double-click resets a group. HDR and the View menu share one availability check and toggle action for native HDR and supported SDR expansion. The fallback panel retains the segmented Picture, Audio and Subtitles form.

## Owners

- `PlaybackSettingsWindowController.show(for:section:toggle:)` routes commands, binds to the active player and chooses the host. It sends user actions to the player and feeds playback snapshots to the model. [PlaybackSettingsWindowController.swift](../yina/PlaybackSettingsWindowController.swift)
- The native handoff uses the plain-text subrip, srt, text and mov_text codecs. Tracks with embedded positioning keep their own placement. The subtitle preview reads `PlayerCore.subtitleText` through the existing subtitle-change notification. The model uses the sample during gaps, hidden subtitles, or image subtitles. `SubtitleStyles` remains the owner of persisted appearance.
- `PlaybackSettingsModel` owns the shared editable snapshot. `PlaybackSettingsCards` builds the embedded cards; `PlaybackSettingsView` builds the fallback form with native controls. `PlaybackSettingsPanel` owns fallback window sizing and restoration. [PlaybackSettingsView.swift](../yina/PlaybackSettingsView.swift)
- `OSCFloatingView` limits the playback material to the transport row as the settings expand, leaving the individual cards over the video. `MainWindowController.setQuickSettingsHost` selects the stack and keeps the OSC visible. `OSCSettingsExpansion` slides the full-height form from the transport edge while the stack changes size, keeps the form anchored to the moving clip edge during interrupted open and close transitions, and leaves the transport row in place. [OSCSettingsExpansion.swift](../yina/OSCSettingsExpansion.swift)

The standalone fixture covers section selection, EQ band preservation, panel geometry and appearance. From the checkout, compile and run it in an excluded temporary directory.

```sh
xcrun swiftc -parse-as-library yina/PlaybackSettingsView.swift \
  other/tests/playback-settings-smoke.swift -o "$TMPDIR/yina-settings-smoke"
"$TMPDIR/yina-settings-smoke"
```

Compile `yina/OSCSettingsExpansion.swift` with `other/tests/osc-settings-expansion-smoke.swift` to check adaptive sizing, an interrupted close, and reduced-motion dismissal in an unshown AppKit window.
