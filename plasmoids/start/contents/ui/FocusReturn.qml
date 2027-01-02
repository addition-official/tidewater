// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// The window you were in gets the keyboard back when the start menu closes,
// like Windows: closing the menu without opening anything (Escape, the Start
// button, the Meta key) goes back to it.
//
// Plasma keeps no such memory for a popup: as the menu closes, KWin hands the
// keyboard to the last used window on the menu's monitor (the one the mouse
// is on), which can be another window, or one on the other monitor.
//
// Only when you closed the menu itself: each of those ways says so (wanted).
// A menu that closed because you clicked something else (a window, the
// desktop, the search box, the clock) leaves the keyboard with what you
// clicked; taking it away would close that again at once. Nor when something
// was opened from the menu (it gets the keyboard).
import QtQuick
import org.kde.taskmanager as TaskManager

Item {
    id: fr
    property bool handingOff: false     // something was opened from the menu
    property string lastActiveWin: ""   // the last window that had the keyboard
    property string focusBefore: ""     // the window to go back to

    property double wantedUntil: 0
    // You are closing the menu itself (just before or just after it closes)
    function wanted() { wantedUntil = Date.now() + 500; }
    // Something else took the keyboard on purpose: leave it there.
    function cancel() { giveBack.stop(); wantedUntil = 0; }
    // The menu opens: remember the window you are in.
    function remember() {
        cancel();
        handingOff = false;
        focusBefore = winOf(tasks.activeTask) || lastActiveWin;
    }
    // The menu closed.
    function closed() {
        const want = focusBefore;
        focusBefore = "";
        if (!want || handingOff)
            return;
        giveBack.win = want;
        giveBack.tries = 0;
        giveBack.interval = 60;
        giveBack.restart();
    }

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByVirtualDesktop: false
        filterByActivity: false
        filterByScreen: false
        // (the menu itself never shows here: Plasma's popups are not
        // taskbar windows)
        onActiveTaskChanged: { const id = fr.winOf(activeTask); if (id) fr.lastActiveWin = id; }
    }
    function winOf(idx) {
        if (!idx || !idx.valid) return "";
        const ids = tasks.data(idx, TaskManager.AbstractTasksModel.WinIdList) || [];
        return ids.length ? String(ids[0]) : "";
    }
    function taskOfWin(win) {
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.makeModelIndex(i);
            if ((tasks.data(idx, TaskManager.AbstractTasksModel.WinIdList) || []).some(w => String(w) === win))
                return idx;
        }
        return null;
    }
    // A moment after the menu goes (KWin picks its own window as the menu's
    // window closes), and once more in case that came later.
    Timer {
        id: giveBack
        property string win: ""
        property int tries: 0
        interval: 60
        onTriggered: {
            if (tries === 0 && Date.now() > fr.wantedUntil)
                return;          // closed by clicking something else
            if (fr.winOf(tasks.activeTask) !== win) {
                const idx = fr.taskOfWin(win);
                if (idx) tasks.requestActivate(idx);   // closed meanwhile: leave it to KWin
            }
            if (++tries < 2) { interval = 200; restart(); }
        }
    }
}
