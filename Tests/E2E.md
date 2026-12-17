# LayoutZen device checks

Use a dedicated macOS desktop with no personal data. Record the OS, build, CPU, screen arrangement, scale, Dock side, Accessibility status and shortcuts. Prepare two empty, resizable TextEdit documents on a clean desktop and a folder of synthetic files. Note the original frames and all settings to restore. Leave other window tools off. Only change system settings with permission. Do not collect user keystrokes or screenshots of personal windows.

Run **Smoke** first, then all remaining cases for **Full**. For a single case start with the same setup. Use a clean profile for permission and shortcut changes. Mark missing hardware or permissions as blocked.

| Case | Suite | Steps | Pass condition |
| --- | --- | --- | --- |
| W-01 | Smoke | Build with ./build.sh. Run Tests/Live/smoke.sh on the test desktop. Then launch the bundle normally without Accessibility. | Smoke exits normally. The menu shows an enable action and no window moves. No automatic prompt. |
| W-02 | Smoke | Grant Accessibility to the test copy and focus document A. Open the panel, dismiss it with Esc, reopen, select Left half. | A occupies the left work area. B is unchanged. The panel closes and A retains focus. |
| W-03 | Smoke | Press ⌃⌥R, then ⌃⌥→ three times within 1.5 seconds between presses, then ⌃⌥R. | Original, half, two thirds, one third, original. Confirm the right edge stays fixed. |
| W-04 | Smoke | Drag A by its title bar to each side, top, corners and three bottom zones. Cancel once with Esc and once by moving away. Release on one corner. | One preview follows the pointer. LayoutZen applies only the committed zone. Restore returns to the pre-drag frame. |
| W-05 | Full | Test ⌃⌥ with every arrow, Q/E/Z/C, 1–5, Return, X and R. Set 8 pt spacing. Place A and B side by side. | Match the README map. The middle and outside gaps are each 8 pt. The menu bar and visible Dock stay clear. |
| W-06 | Full | Attach another display above or left with a different scale. Use ⌃⌥⌘←/→ in both directions. Unplug it, then restore or move. | Windows fit the destination work area. One display gives non-destructive feedback. No window is lost on a removed screen. |
| W-07 | Full | Remap Center. Try a duplicate, a bare letter and Esc. Clear, relaunch, then reset. | Invalid choices do not replace a binding. Clearing persists. Reset restores all default shortcuts. |
| W-08 | Full | Drag a file and select text near an edge, resize a document, disable drag snapping, try a full-screen app and a fixed-size panel. | No unintended snap or stuck preview. Other apps and desktop settings remain unchanged. |
| W-09 | Full | Revoke access while running, retry a shortcut, re-enable and wait two seconds. Switch focus rapidly. Quit. | No actions while denied. Controls recover. No stale target moves. No hotkeys or overlays remain after quit. |
| W-10 | Full | Check light and dark appearances, secondary click, ⌘, from the panel, and System. | Both panels remain legible. Login controls match the system and an unprovisioned updater is unavailable. |

Report each ID, observed frame and delta, pass/fail/blocked, and cleanup. Restore settings, permissions, display arrangement and original frames. Close the disposable documents and quit the test copy. Add regressions to LayoutTests or SettingsTests as appropriate. A snapshot or command-line smoke pass alone does not verify system-wide interaction.
