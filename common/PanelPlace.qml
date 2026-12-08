// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Keeps Plasma's idea of where the panel window is in step with its monitor.
//
// Plasma places every widget popup (calendar, quick settings, notifications)
// from the panel window's own position (libplasma, PopupPlasmaWindow and
// TransientPlacementHelper::popupRect). On Wayland that position is only
// Plasma's bookkeeping: the compositor puts the panel where it belongs either
// way. After monitors are rearranged, Plasma 6.6.7 can leave it behind: seen
// with "monitor 2 moved to the left of monitor 1", where the panel window
// still said x 0 while its monitor (Qt and Plasma both agreed) started at
// 1920. Every popup then opened squashed against the monitor's left edge.
//
// PanelView::moveEvent (plasma-workspace) works the position out again from
// the monitor whenever the window is not inside it, so when the window says
// it is outside its monitor, this moves it just outside on purpose to get
// Plasma to put it right. A few tries at most per change, so it can never
// fight Plasma.
import QtQuick
import QtQuick.Window

Item {
    id: place
    width: 0
    height: 0
    readonly property var win: Window.window
    readonly property rect screenRect: Qt.rect(Screen.virtualX, Screen.virtualY, Screen.width, Screen.height)
    property int tries: 0

    function inside() {
        const s = screenRect;
        return win.x >= s.x && win.y >= s.y
            && win.x + win.width <= s.x + s.width
            && win.y + win.height <= s.y + s.height;
    }
    function check() {
        if (!win || screenRect.width <= 0 || screenRect.height <= 0 || win.width <= 0)
            return;
        if (inside()) {
            tries = 0;
            return;
        }
        if (tries >= 3)
            return;
        tries++;
        win.x = screenRect.x - 1;   // outside on purpose: Plasma re-places it
        settle.restart();
    }
    // Plasma and Qt finish a monitor change in several steps: look once
    // things have settled, and again after a nudge
    Timer {
        id: settle
        interval: 400
        onTriggered: place.check()
    }
    onScreenRectChanged: { tries = 0; settle.restart(); }
    onWinChanged: { tries = 0; settle.restart(); }
    Connections {
        target: place.win
        function onXChanged() { settle.restart(); }
        function onYChanged() { settle.restart(); }
        function onWidthChanged() { settle.restart(); }
        function onHeightChanged() { settle.restart(); }
    }
}
