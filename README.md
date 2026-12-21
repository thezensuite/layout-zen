<p align="center"><img src="Resources/AppIcon.png" width="108" alt="LayoutZen icon"></p>
<h1 align="center">LayoutZen</h1>
<p align="center">Arrange windows with shortcuts, screen edges, or the menu bar.</p>
<p align="center">macOS 14+ · English · GPL-3.0-only</p>

[Download LayoutZen and its SHA-256 checksum](https://github.com/thezensuite/layout-zen/releases/latest)

## Use

Open LayoutZen and choose **Enable Accessibility…** in its menu bar panel. Allow this copy of the app in System Settings → Privacy & Security → Accessibility. You can still configure shortcuts and spacing without permission. Only optional window thumbnails use Screen Recording access.

Click the menu bar icon for a visual layout picker. Escape closes the panel. Press ⌘, in the panel or right-click the icon for Settings. Single-window actions apply to the focused standard window. A fixed-size app, a full-screen window or an app with a minimum width can limit the result.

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

In **Shortcuts**, find the layout by its menu bar diagram or name. Click its shortcut and record a key with Control, Option or Command. Add Shift if desired. Click × to clear a shortcut. A warning means macOS refused a registration. Letter labels follow physical US keyboard positions. When upgrading from the earlier preview, custom and cleared bindings take priority. If a custom key occupies a new default, the new action stays unassigned. Reset All restores the table above.

### Multiple windows

Open the menu bar panel and choose a diagram under **Multiple windows**. The darker cell in light mode or brighter cell in dark mode marks the focused window. Hover over a diagram for its name. To run a layout with one keystroke, assign it under **Settings → Shortcuts → Multiple windows**. All eight start unassigned and the existing 22 shortcuts stay intact.

| Command | Windows | Placement |
| --- | --- | --- |
| Left & Right, Top & Bottom | 2 | Focused window on the left or top, next window opposite |
| Left & Quarters, Right & Quarters | 3 | Focused window in the named half, next two stacked on the other side |
| Corner Tiles | 4 | Two rows of two |
| Thirds Tiles, Fourths Tiles | 3 or 4 | Equal columns, or rows on portrait displays |
| Sixths Tiles | 6 | Three columns and two rows, reversed on portrait displays |

LayoutZen fills the remaining cells in reading order, taking windows from front to back on the focused display in the current Space. Two documents from the same app can participate. Hidden apps, minimized windows, full-screen windows and fixed-size neighbors are skipped. The command keeps focus on the original window and bypasses Layout Helper. Use **Restore** on each window separately.

The command checks for enough eligible windows before moving any. If an app refuses a size, LayoutZen tries to undo the changes while the selection is still valid. A focus, Space or display change interrupts the operation. The app never substitutes another window for a closed document. Some indistinguishable windows cannot be arranged safely.

### Resize adjacent windows

In **Settings → Layouts → Resize adjacent windows**, turn on any combination of the following actions. They start off.

- **After dragging a window edge** updates neighbors when you release the mouse. For example, drag the left window of a 50/50 pair to 60% and the right window takes the other 40%. This works with **Drag to snap** off.
- **When using Larger or Smaller** adjusts the other windows after each size step (⌃⌥= or ⌃⌥− by default).
- **When cycling half or corner sizes** moves the shared edge when a repeated command changes a half or corner width. Choose **Cycle sizes** under **Repeated shortcuts** to try it.

The windows must touch or be separated by the configured spacing. LayoutZen checks the original shared edges on this display, keeps the gap and leaves the far edges in place. A half next to two quarters can resize both neighbors together. Moving the whole window or changing the focused app does not link the windows into a permanent group.

These actions follow the [Rectangle Pro keyboard commands](https://rectangleapp.com/pro/docs/keyboard-shortcuts/) and [adjacent adjustment options](https://rectangleapp.com/pro/docs/behavior/#adjacent-adjustments). Window selection, ordering and unassigned keys above describe LayoutZen.

### Repeat a shortcut

In **Layouts**, choose what happens when you repeat a command. Repeats use the most recent placement of the same window, with no timer. Moving or resizing a window manually starts a new sequence. Restore remembers the original frame across placements for up to 80 windows in this session.

- **Move to adjacent display** is the default. Press ⌃⌥→ to use the right half. Press again to land on the left half of the next display. A single display keeps the original half. The up and down shortcuts follow vertically stacked displays.
- **Cycle sizes** changes halves and corner widths from ½ to ⅔ to ⅓. **Move, then cycle sizes** starts cycling at the last display edge.
- **Cycle displays** repeats the layout on the next display. **Cycle corners and sizes** steps through corner positions and changes the size of halves. **Switch sides** alternates opposite halves on one screen.
- **Keep the same layout** disables repeat sequences. Otherwise, D and G with ⌃⌥ step through the thirds in opposite directions and E and T alternate the outer two-thirds positions. In Cycle displays mode, changing displays takes precedence.

### Maximize and go back

Use **Maximize** (⌃⌥↩) to fill the work area with your configured spacing. Two independent options in **Settings → Layouts** start off.

- **Repeat Maximize shortcut to restore** returns to the size and position just before Maximize. For example, snap left, maximize, then press ⌃⌥↩ again to get the left half back. **Restore** (⌃⌥⌫) still returns to the frame before the first snap.
- **Double-click title bar to maximize** lets you double-click an empty part of a standard title bar to maximize, then double-click again to go back. This also works with drag snapping off. In **System Settings → Desktop & Dock**, set the title bar double-click action to **No Action** (**Do Nothing** on older versions). LayoutZen leaves this setting untouched and skips the gesture while macOS handles it. Some apps use custom title bars that LayoutZen cannot identify.

### Drag a window

Drag a title bar until the pointer reaches a target. Release to accept the preview, move away to clear it or press Esc to cancel. Drag a placed window away to recover its previous size under the pointer.

| Pointer location | Landscape | Portrait |
| --- | --- | --- |
| Corner | Corresponding quarter | Corresponding quarter |
| Top edge | Maximize | Maximize |
| Side just below or above a corner | Top or bottom half | Top or bottom half |
| Remaining side edge | Left or right half | Top, middle or bottom third |
| Bottom edge | Left, middle or right third | Left or right half |

Slide from an outer third along the same edge into the middle to cover two thirds. Going straight to the middle gives just the middle third. Open **Settings → Layouts** to control drag snapping and repeated shortcuts.

Use the **Window spacing** slider or the arrows next to the value to set a gap of 0–32 pt. The half, third and quarter previews update together without moving any windows.

On macOS 15 and later, LayoutZen rechecks half and corner snaps after native tiling settles so that system margins do not replace your gap. If two previews appear, turn off the competing macOS tiling options in Desktop & Dock or disable this app's drag feature. LayoutZen never writes system tiling settings.

### Layout Helper

Turn on **Settings → Layouts → Layout Helper** to choose a neighbor after a drag snap. It starts off. **Also show for shortcuts and menu commands** is a separate opt-in. The chooser follows [Rectangle 2.0.6](https://github.com/rxhanson/Rectangle/tree/v2.0.6/Rectangle/LayoutHelper) for the split layouts available in LayoutZen.

- Snap a window to a half, corner, third or two-thirds region. The chooser appears in the first empty region on that display. It respects the actual window size, configured gap and existing visible tiles. Stage Manager suspends the helper.
- Click a card or use arrows or Tab, then Return or Space. The first arrow or Tab reveals focus after a drag. A shortcut starts with the first card focused. A minimized window restores only when selected.
- To fill the display with the first snapped window instead, click the diagonal arrows next to × or use the Maximize shortcut (⌃⌥↩ by default). The chooser closes. Any neighbors you already placed keep their frames.
- Continue in reading order until all regions are filled or there are no more candidates. Press Esc, click × or click outside to stop. Windows already placed stay in position. Use **Restore** on each window separately.

The chooser lists standard windows of visible apps on the same display, including minimized windows. Icons and titles work with Accessibility alone. When enabling the helper, choose **Use Icons and Titles** or **Enable Window Thumbnails…**. You can also enable thumbnails later in the picker or in Layouts. Only thumbnails need Screen Recording access. LayoutZen uses temporary, per-window images only while choosing. Nothing is saved to disk. Minimized, ambiguous or unavailable previews fall back to icons. See [NOTICE](NOTICE) for Rectangle attribution.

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

For a patch release, follow the [GitHub release guide](ci/README.md). Run **LayoutZen release** on the reviewed main commit. Rehearse first, then publish the verified artifact and run **Zen Suite plugin**.

### Local distribution tools

For local testing or a separately coordinated release, use the original signing Mac. Check that the version in the checkout matches the current release before preparing another increment.

1. Start from a clean feature branch containing the latest remote main. Run `swift package resolve` and keep the pull request open so the version commit triggers all three macOS jobs. A manual run of the same workflow on that exact branch and commit also works.
2. Use the existing Sparkle Keychain account `com.thezensuite.LayoutZen`. Check its public key with the pinned Sparkle `bin/generate_keys --account com.thezensuite.LayoutZen -p` against `SUPublicEDKey`. Keep the private key in Keychain. Rehearse a patch with `./release.py patch` or substitute `minor` for a minor release. This local rehearsal tests the feed without submitting to Apple or publishing.
3. Set `SIGN_IDENTITY` to the full Developer ID Application certificate name and `NOTARY_PROFILE` to the local notarytool Keychain profile name. Use `./release.py patch --notarize` to test Apple distribution without publishing. LayoutZen signs the nested Sparkle helpers first, staples tickets to the app and disk image, then computes the checksum and signs the final disk image and appcast with Sparkle.
4. With approval to publish and advance main, run `./release.py patch --publish --notes /path/to/notes.md` with English notes and links to the exact source archive and build instructions. The script builds a notarized candidate, pushes the version commit, waits for CI, verifies the draft, advances main and checks the public assets. A prepared candidate can be retried with `./release.py --publish --resume DIR`.

The [signed appcast](https://github.com/thezensuite/layout-zen/releases/latest/download/appcast.xml) follows the latest stable release. Keep the bundle ID, signing account and Developer ID team consistent across upgrades. Distribute only the final notarized image.

## Standalone app and library

The LayoutZen executable and an embedding host use the same LayoutZenModule library product.
Import LayoutZenModule and ZenModule, then register LayoutZenModule() with ZenModuleHost.
Registration is inert. Start shared services once in the host, enable the module explicitly,
and await disable or shutdown before discarding it. Embedded settings use an isolated domain.
The standalone launcher retains the existing app identity, updater and settings.
Use the full ZenKit revision in Package.swift across all feature dependencies until the module API is tagged.

## License

LayoutZen is licensed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). See [NOTICE](NOTICE) for the original ZenTemplate MIT terms. Each [release](https://github.com/thezensuite/layout-zen/releases) provides source archives for that version.
