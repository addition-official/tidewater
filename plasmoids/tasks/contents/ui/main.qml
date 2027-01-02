// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Icon taskbar: the active app on a light accent
// pill, a short accent bar under it, a dot per open window under the others.
// Window data comes from Plasma's own task model (the one its taskbar uses).
import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import "common"
// ~/.local/share/tidewater/qml (install.sh puts it there): Tidewater's
// settings, shared by every Tidewater widget.
import "../../../../../tidewater/qml"

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea

    // Right-click > "Tidewater settings...": opens the start button's settings
    // page, where all of Tidewater is set up (hidden without a start button).
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: "Tidewater settings..."
            icon.name: "configure"
            visible: Settings.canOpen
            onTriggered: Settings.openSettings()
        }
    ]

    Palette {
        id: design
    }

    // No Plasma widget tooltip here: it fought with the preview card.
    toolTipMainText: ""
    toolTipSubText: ""

    TaskManager.VirtualDesktopInfo {
        id: desktops
    }
    TaskManager.ActivityInfo {
        id: activities
    }

    TaskManager.TasksModel {
        id: tasks
        virtualDesktop: desktops.currentDesktop
        screenGeometry: Plasmoid.containment.screenGeometry
        activity: activities.currentActivity
        // Each desktop shows only its own windows (like a separate PC). Pinned
        // apps and windows set to "all desktops" still show everywhere.
        // Tidewater's settings can switch back to showing every desktop's apps.
        filterByVirtualDesktop: !Settings.showAllDesktops
        filterByActivity: true
        filterByScreen: false
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortManual
        // Pinned apps keep their places, also while running and after Plasma
        // restarts: launchInPlace puts a running pinned app in its pin's slot,
        // but Plasma only does that with separateLaunchers on (as its own
        // icons-only taskbar has it). With it off, running pinned apps came back
        // in the order their windows opened, and the next drag saved that order.
        // Open apps that aren't pinned go after the pinned ones.
        separateLaunchers: true
        launchInPlace: true
        hideActivatedLaunchers: true
        onLauncherListChanged: Plasmoid.configuration.launchers = launcherList
        Component.onCompleted: launcherList = Plasmoid.configuration.launchers
    }

    // Pins can change from outside (the start menu's "Pin to taskbar"):
    // follow the saved list whenever it differs from what's shown.
    readonly property var savedLaunchers: Plasmoid.configuration.launchers
    onSavedLaunchersChanged: {
        if (String(tasks.launcherList) !== String(savedLaunchers))
            tasks.launcherList = savedLaunchers;
    }

    // These options used to be saved in this taskbar's own settings. Hand them
    // to the start widget, which moves them into Tidewater's settings once.
    Component.onCompleted: {
        Settings.offerLegacy("tasks", {
            alignment: Plasmoid.configuration.alignment,
            iconSize: Plasmoid.configuration.iconSize,
            expand: Plasmoid.configuration.expand,
            showAllDesktops: Plasmoid.configuration.showAllDesktops
        });
        watch();    // start listening for badges and progress
    }

    // sized from the bar thickness (52); icon size and alignment are Tidewater's settings
    readonly property real k: Math.max(0.7, design.unit)
    readonly property int iconSize: Settings.iconSize
    readonly property int buttonHeight: Math.min(48, Math.max(Math.round(48 * design.unit), iconSize + 12))
    readonly property bool alignLeft: Settings.alignment === "left"
    readonly property int pad: Math.round(12 * k)
    readonly property int spacing: Math.max(2, Math.round(6 * design.unit))

    // ---- the buttons ---------------------------------------------
    property Item strip: null
    property Item buttons: null         // the Repeater
    // Win+1 to Win+9: plasmashell calls this on the widget that says it is a
    // taskbar (X-Plasma-Provides in metadata.json)
    function activateTaskAtIndex(index) {
        const t = buttons ? buttons.itemAt(index) : null;
        if (!t)
            return;
        if (t.isGroup)
            cycleGroup(t);
        else
            t.leftClick();
    }
    // The app's next window (Win+number again, Ctrl+click), like Windows
    function cycleGroup(t) {
        hidePreview();
        const n = t.windowCount;
        let now = -1;
        for (let i = 0; i < n; ++i)
            if (tasks.data(tasks.makeModelIndex(t.index, i), TaskManager.AbstractTasksModel.IsActive) === true)
                now = i;
        if (n > 0)
            tasks.requestActivate(tasks.makeModelIndex(t.index, (now + 1) % n));
    }
    // Tell KWin where each window's button is: minimizing goes there.
    function publishGeometry() {
        for (let i = 0; buttons && i < buttons.count; ++i) {
            const b = buttons.itemAt(i);
            const t = b && !b.visible && strip ? strip.moreButton : b;
            if (b && !b.isLauncher && b.model.IsStartup !== true)
                tasks.requestPublishDelegateGeometry(tasks.makeModelIndex(i), Qt.rect(0, 0, t.width, t.height), t);
        }
    }
    Timer { id: geometryTimer; interval: 500; onTriggered: root.publishGeometry() }

    // ---- window previews (hover card) ----------------------------
    property var hoveredTask: null
    property var previewWindows: []
    // True while the card is open because an app with several windows was
    // clicked (not just hovered). A second click on that app closes it again.
    property bool cardByClick: false
    // Goes up on every change in the task model, also changes inside a group
    // (another window of the same app getting focus). Bindings that read
    // windows of a group mention it, so they are worked out again.
    property int modelRev: 0

    // ---- badges and progress -------------------------------------
    // Unread counts and progress (a download, a copy) that apps report for
    // their taskbar icon. Apps send these as D-Bus messages (the "Unity
    // launcher" signal); ../code/launcher-watch.sh waits for them and prints
    // each one, and is run again every time it returns, so the taskbar keeps
    // listening. (Plasma's own badge code is built into Plasma's taskbar
    // widget and can't be used from here.)
    Exec {
        id: exec
    }
    readonly property string watchCmd: {
        const u = Qt.resolvedUrl("../code/launcher-watch.sh").toString();
        return "bash " + exec.q(u.startsWith("file://") ? decodeURIComponent(u.substring(7)) : u);
    }
    // app key (see appKey) -> { count, countVisible, progress, progressVisible, urgent }
    property var badges: ({})
    // "application://org.kde.dolphin.desktop", "applications:org.kde.dolphin.desktop",
    // a .desktop file's path, or an app id: all give "org.kde.dolphin".
    function appKey(s) {
        let t = String(s || "").split("?")[0];
        t = t.substring(Math.max(t.lastIndexOf("/"), t.lastIndexOf(":")) + 1);
        if (t.endsWith(".desktop"))
            t = t.substring(0, t.length - 8);
        return t.toLowerCase();
    }
    // Each message only carries what changed: merge it into what is known.
    // Any program can send these messages, so at most the 64 apps heard from
    // most recently are kept: a flood of made-up app names can't pile up.
    readonly property int maxBadges: 64
    function takeLauncherMessages(out) {
        const next = Object.assign({}, badges);
        let changed = false;
        for (const line of String(out || "").split("\n")) {
            if (line.length > 8192)
                continue;       // real ones are a few hundred bytes
            let msg;
            try {
                msg = JSON.parse(line);
            } catch (e) {
                continue;
            }
            const data = msg && msg.payload && msg.payload.data;
            if (!Array.isArray(data) || data.length < 2 || typeof data[1] !== "object")
                continue;
            const key = appKey(data[0]);
            if (!key)
                continue;
            const was = next[key] || { count: 0, countVisible: false, progress: 0, progressVisible: false, urgent: false };
            const b = Object.assign({}, was);
            const props = data[1];
            const val = name => props[name] ? props[name].data : undefined;
            if (val("count") !== undefined)
                b.count = Math.max(0, Math.round(Number(val("count")) || 0));
            if (val("count-visible") !== undefined)
                b.countVisible = val("count-visible") === true;
            if (val("progress") !== undefined)
                b.progress = Math.max(0, Math.min(1, Number(val("progress")) || 0));
            if (val("progress-visible") !== undefined)
                b.progressVisible = val("progress-visible") === true;
            if (val("urgent") !== undefined)
                b.urgent = val("urgent") === true;
            delete next[key];       // re-added last: the most recent one
            next[key] = b;
            changed = true;
        }
        if (!changed)
            return;
        const keys = Object.keys(next);
        for (let i = 0; i < keys.length - maxBadges; ++i)
            delete next[keys[i]];
        badges = next;
    }
    // The keys an app's row can be found under: its app id as it is (an id can
    // itself end in ".desktop", like org.telegram.desktop), the same without
    // that ending, and the name of its launcher.
    function rowKeys(appId, launcherUrl) {
        return [String(appId || "").toLowerCase(), appKey(appId), appKey(launcherUrl)];
    }
    // Apps that quit: forget what they last reported, so an old count doesn't
    // come back when they start again. Run when a window closes anywhere (not
    // on a desktop switch, which only hides this desktop's rows).
    // Every open window, on any desktop or activity (the taskbar's own list
    // only has this desktop's), to tell whether an app is still running.
    TaskManager.TasksModel {
        id: allWindows
        filterByVirtualDesktop: false
        filterByActivity: false
        filterByScreen: false
        groupMode: TaskManager.TasksModel.GroupDisabled
        onRowsRemoved: Qt.callLater(root.pruneBadges)
    }
    // The keys of every app that has a window open anywhere.
    function liveKeys() {
        const R = TaskManager.AbstractTasksModel;
        const live = {};
        for (let i = 0; i < allWindows.count; ++i) {
            const idx = allWindows.makeModelIndex(i);
            if (allWindows.data(idx, R.IsLauncher) === true)
                continue;
            for (const k of rowKeys(allWindows.data(idx, R.AppId), allWindows.data(idx, R.LauncherUrlWithoutIcon)))
                if (k)
                    live[k] = true;
        }
        return live;
    }
    function pruneBadges() {
        const known = Object.keys(badges);
        if (known.length === 0)
            return;
        const live = liveKeys();
        const gone = known.filter(k => !live[k]);
        if (gone.length > 0)
            clearBadge(gone);
    }
    // An app that quit: forget what it last reported.
    function clearBadge(keys) {
        if (!keys.some(k => k && badges[k]))
            return;
        const next = Object.assign({}, badges);
        for (const k of keys)
            delete next[k];
        badges = next;
    }
    property double watchStarted: 0
    function watch() {
        watchStarted = Date.now();
        exec.run(watchCmd);
    }
    Connections {
        target: exec
        function onFinished(cmd, out, code) {
            if (cmd !== root.watchCmd)
                return;
            root.takeLauncherMessages(out);
            // Back straight away to keep listening. If it returned at once with
            // nothing (busctl missing or not allowed to listen), wait a while
            // before trying again instead of running it over and over.
            if (String(out || "").trim() === "" && Date.now() - root.watchStarted < 5000)
                watchRetry.start();
            else
                root.watch();
        }
    }
    Timer {
        id: watchRetry
        interval: 60000
        onTriggered: root.watch()
    }

    // ---- drag to reorder -------------------------------------------
    // The drag lives here, not in a delegate: moving a row in Plasma's task
    // model can re-sort or rebuild delegates, and a MouseArea inside the
    // dragged delegate loses its grab (or ends up driving a different app).
    // We track the dragged app by a stable key and look its row up each time.
    property string dragKey: ""
    readonly property bool dragging: dragKey !== ""

    function keyFor(url, winIds) {
        return String(url || "") + "|" + (winIds && winIds.length ? String(winIds[0]) : "");
    }
    function keyAt(i) {
        const idx = tasks.makeModelIndex(i);
        return keyFor(tasks.data(idx, TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon), tasks.data(idx, TaskManager.AbstractTasksModel.WinIdList));
    }
    function rowOfKey(key) {
        for (let i = 0; i < tasks.count; ++i)
            if (keyAt(i) === key)
                return i;
        return -1;
    }
    // Row of the app being dragged. If its key changed mid-drag (e.g. the
    // group's first window closed), find it again by its launcher and follow it.
    function dragRow() {
        let row = rowOfKey(dragKey);
        if (row < 0) {
            const url = dragKey.split("|")[0];
            for (let i = 0; url && i < tasks.count; ++i)
                if (keyAt(i).split("|")[0] === url) {
                    row = i;
                    break;
                }
            if (row >= 0)
                dragKey = keyAt(row);
        }
        return row;
    }

    function hoverTask(t) {
        if (dragging)
            return;
        // a card opened by a click turns into a plain hover card on another app
        if (t !== hoveredTask)
            cardByClick = false;
        hoveredTask = t;
        closeTimer.stop();
        if (preview.visible)
            fillPreview();
        else
            openTimer.restart();
    }
    // Qt can report entering the next icon before leaving the previous one:
    // a late leave from an icon that is no longer the hovered one is ignored.
    function leaveTask(t) {
        if (t !== hoveredTask)
            return;
        openTimer.stop();
        closeTimer.restart();
    }
    function hidePreview() {
        openTimer.stop();
        closeTimer.stop();
        preview.visible = false;
    }
    // Click on an app with several windows: show its card straight away (no
    // hover delay) so a window can be picked from it. Clicking the same app
    // again closes the card.
    function toggleGroupCard(t) {
        if (preview.visible && hoveredTask === t && cardByClick) {
            hidePreview();
            return;
        }
        hoveredTask = t;
        openTimer.stop();
        closeTimer.stop();
        fillPreview();
        if (previewWindows.length === 0)
            return;
        cardByClick = true;
        placePreview();
        preview.visible = true;
    }
    // Where a window is in the model *now* (rows shift as other apps open and
    // close, so a row saved when the card opened can point at another app).
    function indexOfWin(winId) {
        const R = TaskManager.AbstractTasksModel;
        const has = idx => (tasks.data(idx, R.WinIdList) || []).some(w => String(w) === winId);
        for (let i = 0; i < tasks.count; ++i) {
            const parent = tasks.makeModelIndex(i);
            if (!has(parent))
                continue;
            const n = tasks.rowCount(parent);
            for (let j = 0; j < n; ++j) {
                const child = tasks.makeModelIndex(i, j);
                if (has(child))
                    return child;
            }
            return parent;
        }
        return null;
    }
    function activateWin(winId) {
        const idx = indexOfWin(winId);
        if (idx)
            tasks.requestActivate(idx);
    }
    function closeWin(winId) {
        const idx = indexOfWin(winId);
        if (idx)
            tasks.requestClose(idx);
    }
    // keep the open card in step with windows opening, closing or renaming
    // (and the active window dots in step with focus moving between windows)
    Connections {
        target: tasks
        function onRowsRemoved() {
            geometryTimer.restart();
            root.modelRev++;
            if (preview.visible)
                Qt.callLater(root.fillPreview);
        }
        function onRowsInserted() {
            geometryTimer.restart();
            root.modelRev++;
            if (preview.visible)
                Qt.callLater(root.fillPreview);
        }
        function onDataChanged() {
            root.modelRev++;
            if (preview.visible)
                Qt.callLater(root.fillPreview);
        }
    }

    function fillPreview() {
        const t = hoveredTask;
        if (!t || !t.model) {
            preview.visible = false;
            return;
        }
        const ids = t.model.WinIdList || [];
        const list = [];
        for (let i = 0; i < ids.length; ++i) {
            const idx = t.isGroup ? tasks.makeModelIndex(t.index, i) : tasks.makeModelIndex(t.index);
            list.push({
                winId: String(ids[i]),
                idx: idx,
                title: tasks.data(idx, Qt.DisplayRole) || t.model.AppName || "",
                minimized: tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized) === true
            });
        }
        if (list.length === 0) {
            preview.visible = false;
            previewWindows = [];
            return;
        }
        // Only swap the list when a window came, went or was minimized: swapping
        // rebuilds the cells with their thumbnails. Titles are kept apart: a
        // title that changes all the time (a terminal's spinner) rebuilt the
        // cells between the press and the release, and clicks were lost.
        const sig = l => JSON.stringify(l.map(w => [w.winId, w.minimized]));
        if (sig(list) !== sig(previewWindows))
            previewWindows = list;
        const titles = {};
        for (const w of list)
            titles[w.winId] = w.title;
        previewTitles = titles;
    }
    property var previewTitles: ({})
    function pickWin(winId) {
        activateWin(winId);
        preview.visible = false;
    }
    function closeFromCard(winId) {
        closeWin(winId);
        // the card refreshes itself once the window is really gone
        if (previewWindows.length <= 1)
            preview.visible = false;
    }
    Timer {
        id: openTimer
        interval: 500
        onTriggered: {
            root.fillPreview();
            if (root.previewWindows.length > 0) {
                root.placePreview();
                preview.visible = true;
            }
        }
    }
    // A card opened by a click gets a little longer to reach before it closes.
    Timer {
        id: closeTimer
        interval: root.cardByClick ? 600 : 300
        onTriggered: if (!cardHover.hovered)
            preview.visible = false
    }

    // The card never gets wider than most of the screen: with more windows
    // than that, it is a list of their titles, like Windows.
    readonly property real cardMaxWidth: {
        const w = Plasmoid.containment.screenGeometry.width;
        return w > 0 ? Math.round(w * 0.8) : 1600;
    }
    readonly property int cellWidth: 176 + 16
    readonly property int cellSpacing: 10
    readonly property int maxCells: Math.max(1, Math.floor((cardMaxWidth - 28 + cellSpacing) / (cellWidth + cellSpacing)))
    readonly property bool asList: previewWindows.length > maxCells

    // Where the card goes: above the hovered icon, kept inside the monitor
    // the icon is on. That monitor is found from Qt's own list of screens by
    // where the icon is: the area Plasma reports for the panel's monitor
    // (containment.screenGeometry) can be off from where the panel really
    // is, and keeping the card inside it pushed the card far away from the
    // icon. (Plasma's own popup placement, visualParent, checks against the
    // monitor Qt *thinks* a window is on, which with several monitors put the
    // card on the wrong one; hence placed by hand.)
    function screenAt(px, py) {
        for (const sc of Qt.application.screens) {
            if (px >= sc.virtualX && px < sc.virtualX + sc.width && py >= sc.virtualY && py < sc.virtualY + sc.height)
                return Qt.rect(sc.virtualX, sc.virtualY, sc.width, sc.height);
        }
        return null;
    }
    function placePreview() {
        const t = hoveredTask;
        if (!t)
            return;
        // The size the card is about to have: the popup window's own size
        // is out of date while it is hidden (Plasma only resizes it when shown).
        const m = preview.margins;
        const w = card.width + (m ? m.left + m.right : 0);
        const h = card.height + (m ? m.top + m.bottom : 0);
        const icon = t.mapToGlobal(0, 0);
        const cx = icon.x + t.width / 2;
        const cy = icon.y + t.height / 2;
        const g = screenAt(cx, cy) || Plasmoid.containment.screenGeometry;
        if (g.width <= 0 || g.height <= 0)
            return;
        const gap = 4;
        let x = Math.round(cx - w / 2);
        // above the panel (below it, for a panel at the top), so the card never
        // covers the bar: the panel's window is the edge
        const win = t.Window.window;
        const bar = win && win.contentItem ? win.contentItem.mapToGlobal(0, 0) : icon;
        const barH = win ? win.height : t.height;
        let y = Plasmoid.location === PlasmaCore.Types.TopEdge
            ? Math.round(Math.max(icon.y + t.height, bar.y + barH) + gap)
            : Math.round(Math.min(icon.y, bar.y) - h - gap);
        x = Math.max(g.x + gap, Math.min(g.x + g.width - w - gap, x));
        y = Math.max(g.y + gap, Math.min(g.y + g.height - h - gap, y));
        preview.x = x;
        preview.y = y;
    }
    onHoveredTaskChanged: if (preview.visible)
        Qt.callLater(placePreview)

    PlasmaCore.Dialog {
        id: preview
        type: PlasmaCore.Dialog.Tooltip
        flags: Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        // Placed by hand (placePreview), so no visualParent: see there.
        location: PlasmaCore.Types.Floating
        // Plasma's own frame (with KWin's shadow and blur). A card drawn by
        // hand on a frameless (NoBackground) popup never showed up on Wayland.
        backgroundHints: PlasmaCore.Dialog.StandardBackground
        visible: false
        onVisibleChanged: {
            if (visible)
                Qt.callLater(root.placePreview);
            else
                root.cardByClick = false;
        }
        // the card grows and shrinks with the number of windows: stay centered
        onWidthChanged: if (visible)
            root.placePreview()
        onHeightChanged: if (visible)
            root.placePreview()

        mainItem: Item {
            id: cardWindow
            width: card.width
            height: card.height
            HoverHandler {
                id: cardHover
                onHoveredChanged: if (!hovered)
                    closeTimer.restart()
                else
                    closeTimer.stop()
            }

            Item {
                id: card
                width: Math.min(root.cardMaxWidth, Math.max(header.implicitWidth, root.asList ? titleList.width : cells.implicitWidth) + 28)
                height: header.height + (root.asList ? titleList.height : cells.height) + 38

                Row {
                    id: header
                    x: 14
                    y: 12
                    spacing: 12
                    height: 40
                    Kirigami.Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36
                        source: root.hoveredTask ? root.hoveredTask.model.decoration : ""
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            // a long name is cut short to fit the card (36 icon + 12 gap)
                            width: Math.min(implicitWidth, root.cardMaxWidth - 28 - 48)
                            elide: Text.ElideRight
                            text: root.hoveredTask ? (root.hoveredTask.model.AppName || root.hoveredTask.model.display || "") : ""
                            textFormat: Text.PlainText   // app/web-supplied text: never render it as HTML
                            font.family: design.font
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            color: design.fg
                        }
                        Text {
                            text: root.previewWindows.length > 1 ? root.previewWindows.length + " windows" : "1 window"
                            font.family: design.font
                            font.pixelSize: 12
                            color: design.mut
                        }
                    }
                }

                Row {
                    id: cells
                    x: 14
                    anchors.top: header.bottom
                    anchors.topMargin: 12
                    spacing: root.cellSpacing
                    Repeater {
                        model: root.asList ? [] : root.previewWindows
                        Rectangle {
                            id: cell
                            required property var modelData
                            width: root.cellWidth
                            height: 99 + 44
                            radius: 6
                            color: cellArea.containsMouse ? design.accC : "transparent"

                            Rectangle {
                                id: shot
                                x: 8
                                y: 8
                                width: 176
                                height: 99
                                radius: 4
                                color: design.s2
                                clip: true
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    width: 40
                                    height: 40
                                    visible: !thumb.item || !thumb.item.hasThumbnail
                                    source: root.hoveredTask ? root.hoveredTask.model.decoration : ""
                                }
                                Loader {
                                    id: thumb
                                    anchors.fill: parent
                                    active: preview.visible && !cell.modelData.minimized
                                    source: "Thumbnail.qml"
                                    onLoaded: item.winId = cell.modelData.winId
                                }
                            }
                            Text {
                                anchors.top: shot.bottom
                                anchors.topMargin: 8
                                x: 8
                                width: 176
                                elide: Text.ElideRight
                                text: root.previewTitles[cell.modelData.winId] || cell.modelData.title
                                textFormat: Text.PlainText   // app/web-supplied text: never render it as HTML
                                font.family: design.font
                                font.pixelSize: 12
                                color: cellArea.containsMouse ? design.accCFg : design.fg
                            }
                            MouseArea {
                                id: cellArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                onClicked: mouse => {
                                    if (mouse.button === Qt.MiddleButton)
                                        root.closeFromCard(cell.modelData.winId);
                                    else
                                        root.pickWin(cell.modelData.winId);
                                }
                            }
                            Rectangle {
                                anchors.right: shot.right
                                anchors.top: shot.top
                                anchors.margins: 4
                                width: 22
                                height: 22
                                radius: 11
                                visible: cellArea.containsMouse || closeArea.containsMouse
                                color: closeArea.containsMouse ? design.s3 : design.s2
                                Glyph {
                                    anchors.centerIn: parent
                                    name: "close"
                                    fallback: "window-close"
                                    size: 14
                                    color: design.fg
                                    fontAvailable: design.hasIconFont
                                }
                                MouseArea {
                                    id: closeArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.closeFromCard(cell.modelData.winId)
                                }
                            }
                        }
                    }
                }

                // Too many windows for pictures: their titles, scrolling
                ListView {
                    id: titleList
                    visible: root.asList
                    x: 14
                    anchors.top: header.bottom
                    anchors.topMargin: 12
                    width: 340
                    height: Math.min(contentHeight, 36 * 12)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.asList ? root.previewWindows : []
                    QQC2.ScrollBar.vertical: ThinScrollBar { tint: design.mut }
                    delegate: Rectangle {
                        id: line
                        required property var modelData
                        width: titleList.width
                        height: 36
                        radius: 6
                        color: lineArea.containsMouse || lineClose.containsMouse ? design.accC : "transparent"
                        Text {
                            x: 10
                            width: parent.width - 48
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            text: root.previewTitles[line.modelData.winId] || line.modelData.title
                            textFormat: Text.PlainText
                            font.family: design.font
                            font.pixelSize: 13
                            color: lineArea.containsMouse || lineClose.containsMouse ? design.accCFg : design.fg
                        }
                        MouseArea {
                            id: lineArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.MiddleButton)
                                    root.closeFromCard(line.modelData.winId);
                                else
                                    root.pickWin(line.modelData.winId);
                            }
                        }
                        Glyph {
                            anchors.centerIn: lineClose
                            visible: lineArea.containsMouse || lineClose.containsMouse
                            name: "close"
                            fallback: "window-close"
                            size: 14
                            color: design.accCFg
                            fontAvailable: design.hasIconFont
                        }
                        MouseArea {
                            id: lineClose
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 26
                            height: 26
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.closeFromCard(line.modelData.winId)
                        }
                    }
                }
            }
        }
    }

    fullRepresentation: Item {
        id: strip
        // Room for a few buttons at least; the ones that don't fit are behind a
        // "..." button, like Windows (they pushed the clock off the screen).
        readonly property int slot: root.iconSize + 2 * root.pad + root.spacing
        readonly property int wanted: Math.max(0, tasks.count * slot - root.spacing)
        readonly property int room: Math.max(1, Math.floor((width + root.spacing) / slot))
        // how many buttons show (the "..." takes the last place)
        readonly property int shown: tasks.count <= room ? tasks.count : Math.max(1, room - 1)
        readonly property alias moreButton: more
        onShownChanged: {
            geometryTimer.restart();
            if (shown >= tasks.count)
                overflow.visible = false;
        }
        Layout.minimumWidth: Math.min(wanted, 4 * slot)
        Layout.preferredWidth: wanted
        Layout.fillHeight: true
        // Fill the bar so the icons can sit left, or centered on the screen.
        Layout.fillWidth: Settings.expand

        // Centered means centered on the screen (like Windows), not in this strip.
        property real centerX: 0
        // The monitor as Qt has it (Screen) and where the strip is as Qt has
        // it (mapToGlobal): both from one source. Plasma's area for the panel's
        // monitor (containment.screenGeometry) stays out of date for a while
        // after monitors are rearranged, and mixing it with Qt's positions put
        // the icons far off centre (seen on Plasma 6.6.7: move the other
        // monitor to the left). Plasma's area is only the fallback.
        readonly property real qtScreenX: Screen.virtualX
        readonly property real qtScreenWidth: Screen.width
        function place() {
            const screen = qtScreenWidth > 0 ? Qt.rect(qtScreenX, 0, qtScreenWidth, 0) : Plasmoid.containment.screenGeometry;
            const here = strip.mapToGlobal(0, 0).x;
            const want = screen.x + (screen.width - row.width) / 2 - here;
            centerX = Math.max(0, Math.min(strip.width - row.width, want));
        }
        onWidthChanged: Qt.callLater(place)
        // resolution/scale changes or moving to another screen keep our width
        readonly property rect screenGeo: Plasmoid.containment.screenGeometry
        onScreenGeoChanged: Qt.callLater(place)
        onQtScreenXChanged: Qt.callLater(place)
        onQtScreenWidthChanged: Qt.callLater(place)
        onXChanged: Qt.callLater(place)
        // the panel's window moved (monitors rearranged): the strip moved with it
        Connections {
            target: strip.Window.window
            function onXChanged() { Qt.callLater(strip.place); }
            function onYChanged() { Qt.callLater(strip.place); }
            function onWidthChanged() { Qt.callLater(strip.place); }
        }
        Component.onCompleted: {
            root.strip = strip;
            root.buttons = repeater;
            Qt.callLater(place);
        }
        Connections {
            target: row
            function onXChanged() { geometryTimer.restart(); }
            function onWidthChanged() {
                Qt.callLater(strip.place);
            }
        }
        Timer {
            interval: 1500
            running: true
            onTriggered: {
                strip.place();
                strip.keepFilesOff();
            }
        }
        // A file dropped on the panel: Plasma made an icon widget of it, there for
        // good. Windows adds nothing. (Dropping widgets works in edit mode.)
        readonly property bool editing: {
            const c = Plasmoid.containment ? Plasmoid.containment.corona : null;
            return !!c && c.editMode === true;
        }
        onEditingChanged: keepFilesOff()
        function keepFilesOff() {
            for (let p = strip.parent; p; p = p.parent)
                if (p.appletRequestsInhibitDnD !== undefined)
                    p.appletRequestsInhibitDnD = !editing;
        }

        // Right-click on an empty spot: Tidewater's settings (they live with
        // the start button). Without a start button, Plasma's own menu instead.
        // Left click on an empty spot closes the window card.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | (Settings.canOpen ? Qt.RightButton : Qt.NoButton)
            onClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    root.hidePreview();
                else
                    stripMenu.open(mouse.x, mouse.y);
            }
            PlasmaExtras.Menu {
                id: stripMenu
                visualParent: strip
                PlasmaExtras.MenuItem {
                    readonly property string app: {
                        const o = Settings.searchOwner(Plasmoid.containment ? Plasmoid.containment.screen : -1);
                        const ids = ["org.kde.plasma-systemmonitor.desktop", "org.gnome.SystemMonitor.desktop", "gnome-system-monitor.desktop"];
                        return o ? ids.find(i => !!o.appsById[i]) || "" : "";
                    }
                    visible: app !== ""
                    text: "Task Manager"
                    icon: "utilities-system-monitor"
                    onClicked: Settings.searchOwner(Plasmoid.containment ? Plasmoid.containment.screen : -1).launch(app)
                }
                PlasmaExtras.MenuItem {
                    text: "Tidewater settings..."
                    icon: "configure"
                    onClicked: Settings.openSettings()
                }
            }
        }

        Row {
            id: row
            // Always left to right, also in right-to-left languages: the drag
            // maths below count slots from the left.
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            anchors.verticalCenter: parent.verticalCenter
            x: root.alignLeft || !Settings.expand ? 0 : strip.centerX
            Behavior on x {
                NumberAnimation {
                    duration: 150
                }
            }
            spacing: root.spacing

            Repeater {
                id: repeater
                model: tasks

                delegate: Item {
                    id: task
                    visible: index < strip.shown
                    required property var model
                    required property int index

                    readonly property var modelIndex: tasks.makeModelIndex(index)
                    readonly property bool isLauncher: model.IsLauncher === true
                    readonly property bool isActive: model.IsActive === true
                    readonly property bool isGroup: model.IsGroupParent === true
                    readonly property int windowCount: isLauncher ? 0 : (isGroup ? model.ChildCount : 1)
                    // (a handler: it also sees the mouse over Plasma's tooltip area,
                    // whose own "hovered" stayed on after a right-click menu)
                    HoverHandler { id: hover }
                    readonly property bool hovered: hover.hovered
                    onHoveredChanged: {
                        if (hovered && !isLauncher)
                            root.hoverTask(task);
                        else
                            // a late leave is ignored there; entering a pinned app
                            // (no card of its own) closes the card of the last one
                            root.leaveTask(hovered ? root.hoveredTask : task);
                    }
                    readonly property string key: root.keyFor(model.LauncherUrlWithoutIcon, model.WinIdList)
                    // Unread count and progress the app reports (see root.badges),
                    // only while it runs, like Windows.
                    readonly property var badgeKeys: root.rowKeys(model.AppId, model.LauncherUrlWithoutIcon)
                    readonly property var badge: {
                        if (isLauncher)
                            return null;
                        for (const k of badgeKeys)
                            if (k && root.badges[k])
                                return root.badges[k];
                        return null;
                    }
                    // asked for attention, and you have been there since
                    property bool seen: false
                    onIsActiveChanged: if (isActive) seen = true
                    onBadgeChanged: seen = isActive || (seen && !!badge && badge.urgent)
                    readonly property int badgeCount: badge && badge.countVisible ? badge.count : 0
                    readonly property bool showProgress: !!badge && badge.progressVisible
                    readonly property bool beingDragged: root.dragging && root.dragKey === key

                    // Which dot (one per window, at most 4) is the long bar: the
                    // one of the window that has focus, -1 when none has it.
                    // With more windows than dots, a focused window past the
                    // last dot puts the bar on the last dot.
                    readonly property int activeDot: {
                        root.modelRev;   // read again when focus moves inside the group
                        if (!isActive || windowCount < 1)
                            return -1;
                        if (!isGroup)
                            return 0;
                        const dots = Math.min(4, windowCount);
                        for (let i = 0; i < windowCount; ++i) {
                            const child = tasks.makeModelIndex(index, i);
                            if (tasks.data(child, TaskManager.AbstractTasksModel.IsActive) === true)
                                return Math.min(i, dots - 1);
                        }
                        return 0;   // the app is active but no window says so yet
                    }

                    // Left click (the drag layer above the row forwards it here).
                    // An app with several windows opens its card to pick one from.
                    function leftClick() {
                        if (task.isGroup) {
                            root.toggleGroupCard(task);
                            return;
                        }
                        root.hidePreview();
                        if (task.isActive) {
                            tasks.requestToggleMinimized(task.modelIndex);
                        } else {
                            tasks.requestActivate(task.modelIndex);
                        }
                    }

                    width: root.iconSize + 2 * root.pad
                    height: root.buttonHeight

                    Rectangle {
                        anchors.fill: parent
                        radius: Math.round(14 * root.k)
                        color: task.isActive ? design.accC : task.hovered ? design.s2 : "transparent"
                        Behavior on color {
                            ColorAnimation {
                                duration: 120
                            }
                        }
                        // demands attention
                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            color: design.r.warning
                            opacity: task.model.IsDemandingAttention || (task.badge && task.badge.urgent && !task.seen) ? 0.25 : 0
                        }
                    }

                    Kirigami.Icon {
                        anchors.centerIn: parent
                        scale: task.beingDragged ? 1.12 : 1
                        Behavior on scale {
                            NumberAnimation {
                                duration: 100
                            }
                        }
                        width: root.iconSize
                        height: root.iconSize
                        source: task.model.decoration
                        opacity: task.model.IsStartup ? 0.5 : 1

                        // Unread count, on the icon's top-right corner (99+ past 99):
                        // red with bold white digits, like an unread badge anywhere,
                        // inside the button, with a ring in the color behind it that
                        // separates it from the icon.
                        Rectangle {
                            id: badgeRing
                            visible: task.badgeCount > 0
                            readonly property int h: Math.max(15, Math.round(root.iconSize * 0.5))
                            readonly property bool wide: task.badgeCount > 99
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.rightMargin: -Math.round(h * 0.3)
                            anchors.topMargin: -Math.round(h * 0.3)
                            height: h
                            width: Math.max(h, badgeText.implicitWidth + Math.round(h * 0.55))
                            radius: h / 2
                            color: task.isActive ? design.accC : task.hovered ? design.s2 : Kirigami.Theme.backgroundColor
                            Rectangle {
                                anchors.fill: parent
                                anchors.margins: 1.5
                                radius: height / 2
                                color: "#e0393e"
                                Text {
                                    id: badgeText
                                    anchors.centerIn: parent
                                    text: badgeRing.wide ? "99+" : String(task.badgeCount)
                                    font.family: design.font
                                    font.pixelSize: Math.round(badgeRing.h * (badgeRing.wide ? 0.58 : 0.66))
                                    font.bold: true
                                    color: "white"
                                }
                            }
                        }
                    }

                    // Under the button: a dot per window, the focused window's dot
                    // drawn as a long accent bar. While the app reports progress (a
                    // download, a copy), a progress bar takes their place, like Windows.
                    Rectangle {
                        visible: task.showProgress
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height + 1
                        width: Math.round(root.iconSize * 0.9)
                        height: 3
                        radius: 1.5
                        color: design.alpha(design.fg, 0.25)
                        Rectangle {
                            width: Math.max(parent.height, parent.width * (task.badge ? task.badge.progress : 0))
                            height: parent.height
                            radius: parent.radius
                            color: design.acc
                            Behavior on width {
                                NumberAnimation {
                                    duration: 200
                                }
                            }
                        }
                    }
                    Row {
                        visible: !task.showProgress
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height + 1
                        spacing: 3
                        Repeater {
                            model: Math.min(4, task.windowCount)
                            Rectangle {
                                required property int index
                                readonly property bool focused: index === task.activeDot
                                width: focused ? Math.round(22 * root.k) : 3
                                height: 3
                                radius: 1.5
                                color: focused ? design.acc : design.alpha(design.fg, 0.4)
                            }
                        }
                    }

                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        // Left button is handled by the drag layer above the row.
                        acceptedButtons: Qt.MiddleButton | Qt.RightButton
                        onClicked: mouse => {
                            root.hidePreview();
                            if (mouse.button === Qt.RightButton)
                                task.openMenu();
                            else if (mouse.button === Qt.MiddleButton)
                                tasks.requestNewInstance(task.modelIndex);
                        }
                    }

                    // Dragging a file over an app brings its window to the front after
                    // a moment, to drop it there, like Windows.
                    DropArea {
                        anchors.fill: parent
                        onEntered: drag => {
                            if (task.isLauncher) drag.accepted = false;
                            else dragOpen.restart();
                        }
                        onExited: dragOpen.stop()
                        onDropped: dragOpen.stop()
                        Timer {
                            id: dragOpen
                            interval: 500
                            onTriggered: if (task.isGroup) root.toggleGroupCard(task);
                                else tasks.requestActivate(task.modelIndex)
                        }
                    }

                    // Plasma's own tooltip and menu: they open as windows of their own,
                    // so they aren't squeezed into the panel.
                    PlasmaCore.ToolTipArea {
                        id: tip
                        anchors.fill: parent
                        // hidden (not just inactive) on windows so it can't eat their hover
                        visible: task.isLauncher
                        active: task.isLauncher
                        mainText: task.model.display || task.model.AppName || ""
                        textFormat: Text.PlainText   // app-supplied name: never markup
                        location: Plasmoid.location
                    }

                    // The app's own actions ("New private window"), from the start
                    // widget's list of apps, on top of the menu like a jump list.
                    // Made each time it opens (see StartMenu's showAppMenu).
                    property var actionItems: []
                    Component {
                        id: actionItem
                        PlasmaExtras.MenuItem {
                            property var run
                            onClicked: run()
                        }
                    }
                    function openMenu() {
                        for (const old of actionItems) { menu.removeMenuItem(old); old.destroy(); }
                        const made = [];
                        const o = Settings.searchOwner(Plasmoid.containment ? Plasmoid.containment.screen : -1);
                        const key = root.appKey(model.LauncherUrlWithoutIcon);
                        const app = o && key ? o.apps.find(a => root.appKey(a.id) === key) : null;
                        for (const a of (app && app.actions) || []) {
                            const mi = actionItem.createObject(menu, { text: a.name, icon: a.icon || "",
                                run: () => o.launchAction(app.id, a.id) });
                            if (mi) { menu.addMenuItem(mi, actionsEnd); made.push(mi); }
                        }
                        actionItems = made;
                        menu.openRelative();
                    }

                    PlasmaExtras.Menu {
                        id: menu
                        visualParent: task
                        // open away from the panel edge
                        placement: {
                            switch (Plasmoid.location) {
                            case PlasmaCore.Types.TopEdge:
                                return PlasmaExtras.Menu.BottomPosedLeftAlignedPopup;
                            case PlasmaCore.Types.LeftEdge:
                                return PlasmaExtras.Menu.RightPosedTopAlignedPopup;
                            case PlasmaCore.Types.RightEdge:
                                return PlasmaExtras.Menu.LeftPosedTopAlignedPopup;
                            default:
                                return PlasmaExtras.Menu.TopPosedLeftAlignedPopup;
                            }
                        }
                        PlasmaExtras.MenuItem {
                            id: actionsEnd
                            separator: true
                            visible: task.actionItems.length > 0
                        }
                        PlasmaExtras.MenuItem {
                            visible: !task.actionItems.some(a => /^(open )?(a )?new window$/i.test(a.text))
                            text: "New window"
                            icon: "window-new"
                            onClicked: tasks.requestNewInstance(task.modelIndex)
                        }
                        PlasmaExtras.MenuItem {
                            text: task.model.HasLauncher === true ? "Unpin from taskbar" : "Pin to taskbar"
                            icon: task.model.HasLauncher === true ? "window-unpin" : "window-pin"
                            onClicked: task.model.HasLauncher === true ? tasks.requestRemoveLauncher(task.model.LauncherUrlWithoutIcon) : tasks.requestAddLauncher(task.model.LauncherUrl)
                        }
                        PlasmaExtras.MenuItem {
                            separator: true
                            visible: !task.isLauncher
                        }
                        PlasmaExtras.MenuItem {
                            visible: !task.isLauncher
                            text: task.isGroup ? "Close all windows" : "Close window"
                            icon: "window-close"
                            onClicked: tasks.requestClose(task.modelIndex)
                        }
                    }
                }
            }
            Rectangle {
                id: more
                visible: strip.shown < tasks.count
                width: root.iconSize + 2 * root.pad
                height: root.buttonHeight
                radius: Math.round(14 * root.k)
                color: overflow.visible || moreArea.containsMouse ? design.s2 : "transparent"
                Glyph {
                    anchors.centerIn: parent
                    name: "more_horiz"
                    fallback: "overflow-menu"
                    size: 20
                    color: design.fg
                    fontAvailable: design.hasIconFont
                }
                MouseArea {
                    id: moreArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: overflow.toggle()
                }
            }
        }

        // ---- the apps that don't fit ----
        PlasmaCore.Dialog {
            id: overflow
            type: PlasmaCore.Dialog.PopupMenu
            flags: Qt.WindowStaysOnTopHint
            location: PlasmaCore.Types.Floating
            hideOnWindowDeactivate: true
            visible: false
            property double hiddenAt: 0
            onVisibleChanged: if (!visible) hiddenAt = Date.now(); else requestActivate()
            function toggle() {
                // (a click on the button closes it first, as it loses the keyboard)
                if (visible || Date.now() - hiddenAt < 250) { visible = false; return; }
                root.hidePreview();
                place();
                visible = true;
            }
            // (again once it has its real size: the grid is laid out as it shows)
            onWidthChanged: if (visible) place()
            onHeightChanged: if (visible) place()
            function place() {
                const p = more.mapToGlobal(0, 0);
                const g = root.screenAt(p.x + more.width / 2, p.y + more.height / 2) || Plasmoid.containment.screenGeometry;
                const w = grid.width + 16 + (margins ? margins.left + margins.right : 0);
                const h = grid.height + 16 + (margins ? margins.top + margins.bottom : 0);
                const bar = strip.Window.window.contentItem.mapToGlobal(0, 0);
                x = Math.max(g.x + 8, Math.min(g.x + g.width - w - 8, Math.round(p.x + more.width / 2 - w / 2)));
                y = Plasmoid.location === PlasmaCore.Types.TopEdge ? bar.y + strip.Window.window.height + 12
                                                                   : Math.round(bar.y - h - 12);
            }
            mainItem: Item {
                width: grid.width + 16
                height: grid.height + 16
                focus: true
                Keys.onEscapePressed: overflow.visible = false
                Grid {
                    id: grid
                    x: 8
                    y: 8
                    columns: Math.min(6, Math.max(1, tasks.count - strip.shown))
                    spacing: 4
                    Repeater {
                        model: Math.max(0, tasks.count - strip.shown)
                        Rectangle {
                            id: hiddenApp
                            required property int index
                            readonly property Item button: { root.modelRev; return repeater.itemAt(strip.shown + index); }
                            width: root.iconSize + 2 * root.pad
                            height: width
                            radius: 6
                            color: button && button.isActive ? design.accC : hiddenArea.containsMouse ? design.s2 : "transparent"
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: root.iconSize
                                height: root.iconSize
                                source: hiddenApp.button ? hiddenApp.button.model.decoration : ""
                            }
                            Rectangle {
                                visible: !!hiddenApp.button && hiddenApp.button.windowCount > 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 3
                                width: hiddenApp.button && hiddenApp.button.isActive ? 16 : 6
                                height: 3
                                radius: 1.5
                                color: hiddenApp.button && hiddenApp.button.isActive ? design.acc : design.alpha(design.fg, 0.4)
                            }
                            MouseArea {
                                id: hiddenArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                onClicked: mouse => {
                                    const b = hiddenApp.button;
                                    overflow.visible = false;
                                    if (!b) return;
                                    if (mouse.button === Qt.MiddleButton) tasks.requestNewInstance(b.modelIndex);
                                    else if (b.isGroup) root.cycleGroup(b);
                                    else tasks.requestActivate(b.modelIndex);
                                }
                                QQC2.ToolTip.visible: containsMouse
                                QQC2.ToolTip.delay: 500
                                QQC2.ToolTip.text: hiddenApp.button ? (hiddenApp.button.model.AppName || hiddenApp.button.model.display || "") : ""
                            }
                        }
                    }
                }
            }
        }

        // Left button layer over the icons: click to activate, drag sideways to
        // reorder. Hover, middle and right clicks fall through to the icons.
        MouseArea {
            id: dragLayer
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true
            x: row.x
            y: row.y
            width: row.width
            height: row.height
            acceptedButtons: Qt.LeftButton
            hoverEnabled: false
            preventStealing: true   // don't let the panel take the grab mid-drag
            cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor

            property real pressX: 0
            property string pressKey: ""

            function taskAt(x, y) {
                const item = row.childAt(x, y);
                return item && item.key !== undefined ? item : null;
            }
            function finish(commit) {
                if (!root.dragging)
                    return false;
                root.dragKey = "";
                if (commit)
                    tasks.syncLaunchers();   // keep pinned apps in the new order
                return true;
            }

            onPressed: mouse => {
                const t = taskAt(mouse.x, mouse.y);
                pressX = mouse.x;
                pressKey = t ? t.key : "";
                if (!t)
                    mouse.accepted = false;
            }
            onPositionChanged: mouse => {
                if (!pressKey)
                    return;
                if (!root.dragging) {
                    if (Math.abs(mouse.x - pressX) < 10)
                        return;
                    root.hidePreview();
                    root.dragKey = pressKey;
                }
                const from = root.dragRow();
                if (from < 0)
                    return;
                const slot = root.iconSize + 2 * root.pad + root.spacing;
                let target = Math.max(0, Math.min(strip.shown - 1, Math.floor(mouse.x / slot)));
                // Pinned apps stay among the pinned ones and other apps after
                // them (the model refuses anything else): stop at the edge, so
                // a quick drag past it still gets as far as it can.
                const R = TaskManager.AbstractTasksModel;
                const pinnedAt = i => tasks.launcherPosition(tasks.data(tasks.makeModelIndex(i), R.LauncherUrlWithoutIcon)) >= 0;
                let pinned = 0;
                for (let i = 0; i < tasks.count; ++i)
                    if (pinnedAt(i))
                        ++pinned;
                target = pinnedAt(from) ? Math.min(target, Math.max(0, pinned - 1)) : Math.max(target, Math.min(pinned, tasks.count - 1));
                if (target !== from)
                    tasks.move(from, target);
            }
            onReleased: mouse => {
                const wasDrag = finish(true);
                const key = pressKey;
                pressKey = "";
                if (wasDrag)
                    return;
                const t = taskAt(mouse.x, mouse.y);
                if (!t || t.key !== key)
                    return;
                // like Windows: Shift+click opens another window, Ctrl+click goes
                // through the app's windows
                if (mouse.modifiers & Qt.ShiftModifier) {
                    root.hidePreview();
                    tasks.requestNewInstance(t.modelIndex);
                } else if ((mouse.modifiers & Qt.ControlModifier) && t.isGroup)
                    root.cycleGroup(t);
                else
                    t.leftClick();
            }
            onCanceled: {
                finish(true);
                pressKey = "";
            }
        }
    }
}
