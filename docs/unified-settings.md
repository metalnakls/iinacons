# Quick Settings

During playback, Command-comma expands Quick Settings inside the on-screen controls. The floating OSC widens and keeps its playback row beneath the settings. The top and bottom layouts host the same settings view in their existing stacks. Command-comma, Escape and Command-W dismiss the expanded controls. When the active player cannot host Quick Settings, the controller uses a resizable native panel.

The segmented picker selects one of Picture, Audio and Subtitles. The Audio and Subtitles menu commands pass their section to the controller. Picture owns the image adjustments. Audio has three native Bass, Mid and Treble sliders with dB readings. Each edits its group of bands in the ten-band equalizer. Subtitles owns track selection, visibility, delay and styles. The View menu owns the HDR toggle for eligible media.

## Owners

- `PlaybackSettingsWindowController.show(for:section:toggle:)` routes commands, binds to the active player and chooses the host. It sends user actions to the player and feeds playback snapshots to the model. [PlaybackSettingsWindowController.swift](../yina/PlaybackSettingsWindowController.swift)
- `PlaybackSettingsModel.section` is the source of truth for navigation. `PlaybackSettingsView` builds the selected form with native controls. `PlaybackSettingsPanel` owns fallback window sizing and restoration. [PlaybackSettingsView.swift](../yina/PlaybackSettingsView.swift)
- `MainWindowController.setQuickSettingsHost` lets the available video area size the embedded form and keeps the OSC visible. The existing transport row provides playback controls. [MainWindowController.swift](../yina/MainWindowController.swift)

The standalone fixture covers section selection, EQ band preservation, panel geometry and appearance. From the checkout, compile and run it in an excluded temporary directory.

```sh
xcrun swiftc -parse-as-library yina/PlaybackSettingsView.swift \
  other/tests/playback-settings-smoke.swift -o "$TMPDIR/yina-settings-smoke"
"$TMPDIR/yina-settings-smoke"
```
