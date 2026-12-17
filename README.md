<p align="center"><img src="Resources/AppIcon.png" width="108" alt="LayoutZen icon"></p>
<h1 align="center">LayoutZen</h1>
<p align="center">Arrange windows with shortcuts, screen edges, or the menu bar.</p>
<p align="center">macOS 14+ · English · GPL-3.0-only</p>

<!-- zen-downloads -->

## Use

Open LayoutZen and choose **Enable Accessibility…** in its menu bar panel. Allow this copy of the app in System Settings → Privacy & Security → Accessibility. You can still configure shortcuts and spacing without permission. No Screen Recording permission is required.

Click the menu bar icon for a visual layout picker. Escape closes the panel. Press ⌘, in the panel or right-click the icon for Settings. Actions apply to the focused standard window. A fixed-size app, a full-screen window or an app with a minimum width can limit the result.

| Arrange | Default keys | Drag destination |
| --- | --- | --- |
| Left, right, top or bottom half | ⌃⌥ and an arrow | Left or right edge for side halves |
| Top left, top right, bottom left, bottom right | ⌃⌥ and Q, E, Z, C | Corresponding corner |
| Left, middle or right third | ⌃⌥ and 1, 2, 3 | Respective third of the bottom edge |
| Left or right two thirds | ⌃⌥ and 4, 5 | Use the panel or shortcut |
| Maximize within the work area | ⌃⌥ Return | Top edge |
| Center | ⌃⌥ X | Use the panel or shortcut |
| Restore the original frame | ⌃⌥ R | Use the panel or shortcut |
| Previous or next display | ⌃⌥⌘ and left or right | Use the panel or shortcut |

- **Layouts** controls window spacing (0–32 pt), edge dragging, and width cycling. Repeat the left or right shortcut within 1.5 seconds for half, two thirds and one third. Restore keeps the original frame across consecutive placements in this session, for up to 80 windows.
- Drag a title bar to an edge to preview the destination. Move away or press Esc to cancel snapping. On macOS 15 and later, if two previews appear, turn off the competing macOS tiling options in Desktop & Dock or disable this app's drag feature. LayoutZen never writes system tiling settings.
- **Shortcuts** records a key with Control, Option or Command. Add Shift if desired. Click × to clear a shortcut. A warning means macOS refused a registration. Try another combination. Letter labels follow physical US keyboard positions.
- **System** contains login and permission controls. Update checks stay disabled until the first signed release.

## Build and test

Use Xcode 15.4 or later. Run from the repository root.

```sh
swift test
swift test -c release
python3 -B Tests/test_release.py
./build.sh
```

The ad hoc signed app and disk image are in `dist/`. This build has no Apple notarization. See the [device E2E guide](Tests/E2E.md). The unit tests use synthetic data and invisible test windows. The live smoke check opens the actual panel and settings.

## Development

The CI matrix runs on macOS 15, 26 and 27. Each major has its own light and dark references under Tests/References. Review synthetic renders before changing references. Run the live cases separately on a dedicated desktop.

## Release on Apple silicon

1. Check the application name, bundle ID, artwork and shortcuts. Validate both Swift build configurations with the exact ZenKit revision.
2. Verify your repository, origin and bundle ID. Run `swift build`. The SwiftPM artifact contains `bin/generate_keys`. Run it once with `--account com.thezensuite.LayoutZen` on the signing Mac. Keep the private key in Keychain. Put only the public value in `SUPublicEDKey` and add `updates` to the capabilities. Set `SUEnableAutomaticChecks` and `SUAutomaticallyUpdate` to true when desired. Keep the feed verification flags enabled.
3. Commit on a feature branch containing the latest remote main. Keep the download marker above until the first release. Rehearse locally with `./release.py minor`. The first minor release advances 0.0.0 to 0.1.0.
4. When approved, run `./release.py minor --publish --notes /path/to/notes.md` with English notes. The script verifies the signed candidate, waits for CI, checks the draft, advances main, publishes and verifies public assets. Use `./release.py --publish --resume DIR` to retry a prepared candidate.

Publication requires a clean checkout, GitHub CLI access, a matching signing key and an Apple silicon Mac. Sparkle signatures and Apple notarization are separate.

## Standalone app and library

The LayoutZen executable and an embedding host use the same LayoutZenModule library product.
Import LayoutZenModule and ZenModule, then register LayoutZenModule() with ZenModuleHost.
Registration is inert. Start shared services once in the host, enable the module explicitly,
and await disable or shutdown before discarding it. Embedded settings use an isolated domain.
The standalone launcher retains the existing app identity, updater and settings.
Use the full ZenKit revision in Package.swift across all feature dependencies until the module API is tagged.

## License

LayoutZen is licensed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). See [NOTICE](NOTICE) for the original ZenTemplate MIT terms. Each [release](https://github.com/thezensuite/layout-zen/releases) provides source archives for that version.
