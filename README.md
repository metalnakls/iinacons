# YINA

YINA is a video player for Apple Silicon Macs running macOS 27 or later. It builds on IINA and mpv, with a native Metal renderer, HDR playback, subtitles and Picture in Picture. Shared Shows remembers where you left off on a shared drive. Watch Together lets two Macs play the same episode in sync over the local network.

[Download YINA](https://github.com/metalnakls/yina/releases/latest/download/yina.zip) · [Release notes](docs/releases/) · [Report an issue](https://github.com/metalnakls/yina/issues)

## Using YINA

Unzip the download and move `yina.app` to Applications. YINA gets updates from a single Sparkle feed.

On the first normal launch, YINA can import settings and files from an existing IINA profile. If it finds several profiles, you can choose one or skip the import. Existing YINA settings take precedence.

To try factory defaults, launch a separate instance with a temporary profile. Your usual settings, history and plugins stay in your normal profile.

```sh
open -n /Applications/yina.app --args --clean-start
```

For shared-drive setup and joining a room, see [Shared Shows](docs/shared-shows.md) and [Watch Together](docs/shared-show-watch-together.md).

## Working on YINA

The app is in `yina/`. Open `yina.xcodeproj` for the app, command-line tools and Safari extension. The local installer and release scripts live in `other/`, alongside the focused tests in `other/tests/`.

Use Xcode 27 and the project's patched media libraries. The local installer builds against the locked Swift packages, signs the app and updates the copy in Applications. [Build and contribution guide](CONTRIBUTING.md)

YINA is derived from [IINA](https://github.com/iina/iina) and distributed under the [GNU General Public License](LICENSE).
