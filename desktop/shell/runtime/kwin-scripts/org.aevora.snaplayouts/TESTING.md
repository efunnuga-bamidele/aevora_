# Aevora Snap Layouts: manual test checklist

For the owner, on a real Aevora session (Plasma 6 Wayland). Not installed in the image; the
unit tests (`bash tools/tests/test-snap-layouts.sh`) cover the geometry and decisions, this
covers what only a live session can show. Open four or five ordinary app windows first
(Files, Text Editor, Konsole, Firefox). Watch the script's log while testing:
`journalctl --user -f | grep aevora-snaplayouts`.

| # | Do this | Expect |
|---|---------|--------|
| 1 | Drag a window by its title bar to the top middle of the screen (not the very top edge). | A row of six layout miniatures appears just below the top. Moving away from it hides it. |
| 2 | Drag to the very top edge in the middle. | KWin maximises the window as before; the picker never shows in that thin band. |
| 3 | Drag to the left or right edge, and to a corner. | KWin's own half and quarter tiling still work. |
| 4 | Drag onto the picker, hover a zone of a miniature, release. | The window fills that zone. The rest of the layout shows a panel with the other open windows (thumbnail, icon, title). |
| 5 | In the panel, click a window. | It fills the offered zone; the next free zone is offered, until the layout is full or no windows are left. Then all placed windows come to the front, the last one focused. Log: `assist ... -> closing: layout full` (or `no windows left to offer`). |
| 6 | Quarters: place one window, pick two more. | Each pick offers the next quarter. If it closes early, the log line says why (`left out {...}` counts windows skipped as not normal, skip the switcher, fixed size, other desktop). |
| 7 | With the panel open, press Escape. | The panel closes; the windows placed so far come to the front. Log: `assist closed: escape`. |
| 8 | After the panel has closed, press Escape in an app (for example close a dialog, or leave a Firefox fullscreen video). | The app gets Escape as usual: the panel's Escape shortcut exists only while it is open. |
| 9 | With the panel open, click outside it (empty part of the screen). | The panel closes. Log: `assist closed: click`. |
| 10 | With the panel open, press Alt+Tab and pick a window (or click a taskbar entry). | The panel closes and the window you picked stays focused (not pulled back to the layout). Log: `assist closed: activated`. |
| 11 | With the panel open, switch virtual desktop (Ctrl+F1/F2 or Meta+Ctrl+arrow). | You stay on the new desktop; the panel is gone and nothing jumps back. Log: `assist closed: desktop`. |
| 12 | Start a drag onto the picker, hover a zone, then press Escape before releasing. | KWin puts the window back where it was; it is not placed in the zone and no panel opens. |
| 13 | Shift-drag a window into a custom tile (KWin tiling), then drag it onto the picker and drop in a zone. | It takes the layout zone exactly, not the custom tile's size, and later moves do not snap it back to the tile. |
| 14 | Edge-tile a window (drag to the left edge), then pick it from the assist panel for another zone. | It moves to the offered zone and leaves the edge tile. |
| 15 | Second screen: drag a window to the top middle of the other screen and pick a layout. | The picker shows on the screen under the pointer; zones and the assist panel use that screen's work area (not covering its panel). |
| 16 | Close one of the offered windows while the panel is open. | The panel updates; if nothing is left to offer it closes. |
