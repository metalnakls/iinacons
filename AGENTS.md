# Working in this checkout

The main checkout is `~/yina` on `meh`. Run Git, tests and build scripts from this directory. The `yina/` subdirectory contains the app source. Use `git worktree list` to identify linked feature checkouts. The nested `plugin-opensub/` has its own Git history. The Sketch original, recovery bundles and captured traces are local assets.

Use a short level-1 Markdown heading for progress updates during longer tasks.

Before changing the app, read the [native UI and system guide](docs/native-ui-guide.md) and follow its link to the affected feature. Trace the input, state owner, native component and focused check in the current source. Extend that path. When adding a feature, put its shared states, actions, layout and effect styles in their owning component or module and add its entry to the guide in the same commit.

Show the open media filename in the player title bar. Name preview files and windows for the feature, such as `QS Preview`, and show that name in the window. Extend preview content into a transparent thick unified title bar and use native translucent menus.

Use one shared component for equivalent controls and cards. Changes to their shared layout, effects, and interaction must apply to every instance; do not maintain separate implementations for individual cases.

Start new Apple UI in SwiftUI. Use AppKit for the platform behavior it owns. Resolve colors, typography, spacing, materials, blur and motion through native APIs or the feature’s named styles. Verify the user-visible result before the install build. A transport state change belongs in the existing playback button and its rendered regression.

Keep one feature per commit. Include its implementation, tests and docs together. Review the staged diff before committing. Independent changes to settings, OSC movement, seeking or music-mode removal each belong in their own commit.

# Native MCP

Use the native MCP for the requested app, and use the specific MCP when the user names one. If it is unavailable or cannot perform the action, explain the limitation and the exact alternative, and obtain explicit permission before using any alternative. Do not silently substitute another method. Do not steal focus or change the user's window, selection, or zoom without permission.

# Local build and signing

For normal implementation work, finish with `other/build_install.sh`. It builds the locked local packages, signs and verifies `/Applications/yina.app`, and keeps the previous verified app in `.build-backups/yina.app`. The former script name is a compatibility link. “Nightly” in Xcode identifies this local build of YINA. The app uses a single update channel.

Use a dedicated DerivedData directory and exclude it from Time Machine with `tmutil addexclusion` before building. Verify the exclusion with `tmutil isexcluded` and pass the path to `other/build_install.sh`. Keep the pinned `SourcePackages/` and prepared `deps/` available for offline builds.

Use approved elevated local/Keychain access for the build. The installer's `DEFAULT_SIGN_IDENTITY` selects the Apple Development certificate. If a sandboxed run finds no valid identity, retry with approved local Keychain access. The signing key stays in the Keychain. Use `IINA_CODESIGN_IDENTITY` to select a different identity only with the user's approval. Fail on an ambiguous identity.

For build-script, CI/CD or signing changes, or if the installer fails, consult the local [build/install](</Users/wsb/.codex/skills/app-build-install-scripts/SKILL.md>) and [signing](</Users/wsb/.codex/skills/macos-app-signing/SKILL.md>) skills.

# Versions and publishing

`Configs/Deployment.xcconfig` uses `YINA_VERSION` for both bundle version fields. Local installs derive a UTC timestamp. Published builds read the root `VERSION` file. Sparkle requires each published version to increase. Update `VERSION` only on an explicit version-change request and include the bump in the corresponding release commit. YINA maintains its own numbering and preserves upstream history and provenance.

Release from `meh`. Use `other/release.sh --dry-run` to build and verify the ad-hoc signed Release app, make `yina.zip`, and sign the update with the Sparkle Keychain key. Publishing requires explicit push/release authorization. Push the reviewed commit to `yina/meh`, then run `other/release.sh` from that commit. The script tags the YINA version, publishes the release, and deploys the download page and feed through `gh-pages`.

Keep `SUFeedURL` and `SUPublicEDKey` in `yina/Info.plist` tied to YINA's feed and key. Keep the Sparkle private key in the Keychain or CI secret. Preserve `yina/dsa_pub.pem` for the legacy Sparkle fallback.

# Cleanup

Run `other/clean_local_build_artifacts.sh` to preview its candidates. Use `--apply` only when the user requests removal and the listed paths match that request. Preserve the installed app, rotating backup, locked packages, source and Git worktrees.
