// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// KWin script: the window keys as on Windows 11. Plasma's own Meta+Up and
// Meta+Down only ever tile to the top or bottom half of the screen.
//   Meta+Up       maximize; from a side half, its top quarter
//   Meta+Down     restore a maximized window, else minimize it; from a side
//                 half, its bottom quarter
//   Meta+M        minimize all windows (Meta+Shift+M: bring them back)

// Which part of the screen a window is snapped to; null: none.
function snap(w) {
    const t = w.tile;
    if (!t) return null;
    const g = t.relativeGeometry;
    return { half: g.width < 1 && g.height >= 1, whole: g.width >= 1,
             top: g.height < 1 && g.y === 0, bottom: g.height < 1 && g.y > 0 };
}
const FULL = 3;     // maximizeMode: both ways

registerShortcut("Tidewater Up", "Tidewater: Maximize or Snap Up", "Meta+Up", function () {
    const w = workspace.activeWindow;
    if (!w || !w.normalWindow || w.maximizeMode === FULL) return;
    const s = snap(w);
    if (s && (s.half || s.bottom) && !s.whole) workspace.slotWindowQuickTileTop();
    else if (w.maximizable) w.setMaximize(true, true);
});
registerShortcut("Tidewater Down", "Tidewater: Restore, Minimize or Snap Down", "Meta+Down", function () {
    const w = workspace.activeWindow;
    if (!w || !w.normalWindow) return;
    const s = snap(w);
    if (w.maximizeMode === FULL) w.setMaximize(false, false);
    else if (s && !s.whole && !s.bottom) workspace.slotWindowQuickTileBottom();
    else if (w.minimizable) w.minimized = true;
});

let minimized = [];
let active = null;       // the window you were in
registerShortcut("Tidewater Minimize All", "Tidewater: Minimize All Windows", "Meta+M", function () {
    const here = workspace.currentDesktop;
    const now = workspace.stackingOrder.filter(w => w.normalWindow && w.minimizable && !w.minimized
        && (w.onAllDesktops || w.desktops.indexOf(here) >= 0));
    if (now.length === 0) return;         // pressed twice: keep what to bring back
    minimized = now;
    active = workspace.activeWindow;
    for (const w of now) w.minimized = true;
});
registerShortcut("Tidewater Restore All", "Tidewater: Restore Minimized Windows", "Meta+Shift+M", function () {
    for (const w of minimized) if (w && !w.deleted) w.minimized = false;
    if (active && !active.deleted && minimized.indexOf(active) >= 0) workspace.activeWindow = active;
    minimized = [];
    active = null;
});
