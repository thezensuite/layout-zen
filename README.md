<p align="center"><img src="Resources/AppIcon.png" width="108" alt="LayoutZen icon"></p>
<h1 align="center">LayoutZen</h1>
<p align="center">Arrange windows with shortcuts, screen edges, or the menu bar.</p>
<p align="center">macOS 14+ · English · GPL-3.0-only</p>

<!-- zen-downloads -->

## Use

Open LayoutZen and choose **Enable Accessibility…** in its menu bar panel. Allow this copy of the app in System Settings → Privacy & Security → Accessibility. You can still configure shortcuts and spacing without permission. No Screen Recording permission is required.

Click the menu bar icon for a visual layout picker. Escape closes the panel. Press ⌘, in the panel or right-click the icon for Settings. Actions apply to the focused standard window. A fixed-size app, a full-screen window or an app with a minimum width can limit the result.

### Default shortcuts

The 22 defaults follow the [Recommended shortcuts in Rectangle 2.0.6](https://github.com/rxhanson/Rectangle/blob/v2.0.6/Rectangle/WindowAction/WindowAction.swift#L729-L757). Hold Control and Option (⌃⌥) with the keys below. Thirds run from left to right on a landscape display and from top to bottom on a portrait display.

| Action | Keys with ⌃⌥ |
| --- | --- |
| Left, right, top or bottom half | ←, →, ↑, ↓ |
| Top left, top right, bottom left, bottom right | U, I, J, K |
| First, middle or last third | D, F, G |
| First, center or last two thirds | E, R, T |
| Maximize within the work area | Return |
| Maximize height, keeping the current width | Shift + ↑ |
| Larger or smaller in 30 pt steps | =, − |
| Center | C |
| Restore the original frame | Delete (⌫) |
| Previous or next display | Command + ←, → |

In **Shortcuts**, record a key with Control, Option or Command. Add Shift if desired. Click × to clear a shortcut. A warning means macOS refused a registration. Letter labels follow physical US keyboard positions. When upgrading from the earlier preview, custom and cleared bindings take priority. If a custom key occupies a new default, the new action stays unassigned. Reset All restores the table above.

### Repeat a shortcut

In **Layouts**, choose what happens when you repeat a command. Repeats use the most recent placement of the same window, with no timer. Moving or resizing a window manually starts a new sequence. Restore remembers the original frame across placements for up to 80 windows in this session.

- **Move to adjacent display** is the default. Press ⌃⌥→ to use the right half. Press again to land on the left half of the next display. A single display keeps the original half. The up and down shortcuts follow vertically stacked displays.
- **Cycle sizes** changes halves and corner widths from ½ to ⅔ to ⅓. **Move, then cycle sizes** starts cycling at the last display edge.
- **Cycle displays** repeats the layout on the next display. **Cycle corners and sizes** steps through corner positions and changes the size of halves. **Switch sides** alternates opposite halves on one screen.
- **Keep the same layout** disables repeat sequences. Otherwise, D and G with ⌃⌥ step through the thirds in opposite directions and E and T alternate the outer two-thirds positions. In Cycle displays mode, changing displays takes precedence.

### Drag a window

Drag a title bar until the pointer reaches a target. Release to accept the preview, move away to clear it or press Esc to cancel. Drag a placed window away to recover its previous size under the pointer.

| Pointer location | Landscape | Portrait |
| --- | --- | --- |
| Corner | Corresponding quarter | Corresponding quarter |
| Top edge | Maximize | Maximize |
| Side just below or above a corner | Top or bottom half | Top or bottom half |
| Remaining side edge | Left or right half | Top, middle or bottom third |
| Bottom edge | Left, middle or right third | Left or right half |

Slide from an outer third along the same edge into the middle to cover two thirds. Going straight to the middle gives just the middle third. **Layouts** controls drag snapping and the gap between windows (0–32 pt). On macOS 15 and later, if two previews appear, turn off the competing macOS tiling options in Desktop & Dock or disable this app's drag feature. LayoutZen never writes system tiling settings.

### Updates

Open **Settings → System** to manage login, Accessibility and updates. **Auto Update** is on by default. LayoutZen checks daily, downloads a signed update in the background and installs it when you quit. Turn it off to check manually with **Check Now**.

Coming from Preview 1 or 2? Quit LayoutZen, drag the first stable release into Applications and replace the preview once. Both previews lack the public key required to verify updates. Your shortcuts and layout settings use the same app identity. If window controls stop working, check Accessibility for the new copy.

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
