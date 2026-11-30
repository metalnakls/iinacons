# Quick Settings

During playback, Command-comma, a one-second press on the transport, or a secondary click on it toggles Quick Settings inside the on-screen controls. The floating OSC widens and keeps its playback row beneath the settings. Opening and closing use the OSC’s shared visibility timing. The form stays mounted during the closing fade. Reduce Motion and Disable Animations switch the layout immediately. The top and bottom layouts host the same settings view in their existing stacks. Command-comma, Escape and Command-W dismiss the expanded controls. When the active player cannot host Quick Settings, the controller uses a resizable native panel.

The segmented picker selects one of Picture, Audio and Subtitles. The Audio and Subtitles menu commands pass their section to the controller. Picture owns the image adjustments. Audio has three native Bass, Mid and Treble sliders with dB readings. Each edits its group of bands in the ten-band equalizer. Subtitles owns track selection, visibility, delay and the live subtitle preview. Its arrows cycle and immediately apply the persisted style. The View menu owns the HDR toggle for eligible media.

## Owners

- `PlaybackSettingsWindowController.show(for:section:toggle:)` routes commands, binds to the active player and chooses the host. It sends user actions to the player and feeds playback snapshots to the model. [PlaybackSettingsWindowController.swift](../yina/PlaybackSettingsWindowController.swift)
- The subtitle preview reads `PlayerCore.subtitleText` through the existing subtitle-change notification. The model uses the sample during gaps, hidden subtitles, or image subtitles. `SubtitleStyles` remains the owner of persisted appearance.
- `PlaybackSettingsModel.section` is the source of truth for navigation. `PlaybackSettingsView` builds the selected form with native controls. `PlaybackSettingsPanel` owns fallback window sizing and restoration. [PlaybackSettingsView.swift](../yina/PlaybackSettingsView.swift)
- `MainWindowController.setQuickSettingsHost` selects the stack and keeps the OSC visible. `OSCSettingsExpansion` clips the full-height form while the stack changes size, owns interrupted open and close transitions, and leaves the transport row in place. [OSCSettingsExpansion.swift](../yina/OSCSettingsExpansion.swift)

The standalone fixture covers section selection, EQ band preservation, panel geometry and appearance. From the checkout, compile and run it in an excluded temporary directory.

```sh
xcrun swiftc -parse-as-library yina/PlaybackSettingsView.swift \
  other/tests/playback-settings-smoke.swift -o "$TMPDIR/yina-settings-smoke"
"$TMPDIR/yina-settings-smoke"
```

Compile `yina/OSCSettingsExpansion.swift` with `other/tests/osc-settings-expansion-smoke.swift` to check adaptive sizing, an interrupted close, and reduced-motion dismissal in an unshown AppKit window.
