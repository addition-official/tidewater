// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// The search panel, like Windows 11's (sizes measured on screenshots of it):
// shown above the taskbar's search box, and in the start menu while you type.
// Before you type: Recent (what you opened from search, then recent files) on
// the left, Quick searches and Top apps on the right -- what Windows shows with
// its web content ("search highlights") turned off.
// While you type: filter tabs on top, the Best match and the rest grouped by
// kind on the left, and on the right the details of the selected result with
// what you can do with it. A right click on anything offers the same choices.
// No web results. The search itself is the start widget's (box.owner).
import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Item {
    id: panel
    required property var box      // the search box: owner, query, results, selected...
    required property var pal
    width: 832
    height: 865
    property int pad: 25           // left and right edge
    // cards, chips and tiles: a touch lighter than the panel, in light mode
    // white-ish, like Windows
    readonly property color card: pal.dark ? pal.tint : Qt.rgba(1, 1, 1, 0.6)
    readonly property int detailW: Math.min(424, Math.round(width * 0.52))
    readonly property int listW: width - detailW - 2 * pad - 25
    readonly property int rightX: width - pad - detailW

    readonly property var owner: box.owner
    readonly property bool searching: box.query.trim().length > 0
    readonly property var current: box.results.length > 0 ? box.results[Math.min(box.selected, box.results.length - 1)] : null
    // the Recent list, as many as fit (14 at full size, like Windows)
    readonly property var homeItems: owner ? owner.searchHome.slice(0, Math.max(1, Math.min(14, Math.floor((height - 80) / 46)))) : []

    readonly property var tabs: [
        { id: "all", label: "All" },
        { id: "apps", label: "Apps" },
        { id: "documents", label: "Documents" },
        { id: "settings", label: "Settings" },
        { id: "folders", label: "Folders" },
        { id: "photos", label: "Photos" }
    ]
    // the tab that shows only this kind of result
    function tabFor(item) {
        if (!item) return "";
        if (item.kind === "app") return "apps";
        if (item.kind === "setting") return "settings";
        if (item.kind === "file") return item.folder ? "folders" : owner && owner.isPicture(item) ? "photos" : "documents";
        return "";
    }
    function kindLabel(item) {
        const t = tabs.find(x => x.id === tabFor(item));
        return t ? t.label : item ? "Actions" : "";
    }
    function typeLabel(item) {
        if (!item) return "";
        if (item.kind === "app") return "App";
        if (item.kind === "setting") return "System settings";
        if (item.kind === "action") return "Action";
        if (item.folder) return "File folder";
        const m = /\.([A-Za-z0-9]{1,8})$/.exec(item.name || "");
        return m ? m[1].toUpperCase() + " File" : "File";
    }
    // "JPG File · Last modified Yesterday", under a file that is the best match
    function subtitle(item) {
        if (!item || item.kind !== "file" || !item.changed || !owner) return typeLabel(item);
        return typeLabel(item) + " · Last modified " + owner.ago(new Date(item.changed).toISOString()).toLowerCase();
    }
    function done() { box.stopTyping(); }

    // What can be done with an item: { glyph, label, what, arg, keepOpen, task }
    // ("task": one of the app's own, like "New window"). The first one opens it.
    function choicesFor(it) {
        const o = owner;
        if (!it || !o) return [];
        const list = [{ glyph: "open_in_new", label: "Open", what: "open" }];
        if (it.kind === "app") {
            const full = o.appsById[it.id];
            o.pinnedIds; o.taskbarPins;      // worked out again when pins change
            list.push({ glyph: "push_pin", label: o.isPinned(it.id) ? "Unpin from Start" : "Pin to Start", what: "pin", arg: it.id, keepOpen: true });
            list.push({ glyph: "keep", label: o.isOnTaskbar(it.id) ? "Unpin from taskbar" : "Pin to taskbar", what: "taskbar", arg: it.id, keepOpen: true });
            for (const a of (full && full.actions) || [])
                list.push({ glyph: "play_arrow", label: a.name, what: "action", arg: a.id, task: true });
        } else if (it.kind === "file") {
            list.push({ glyph: "folder_open", label: "Open file location", what: "reveal", arg: it.url });
        }
        return list;
    }
    function run(c, it) {
        const o = owner;
        if (!o || !c || !it) return;
        if (c.what === "open") { box.activate(it); return; }
        if (c.what === "action") o.launchAction(it.id, c.arg);
        else if (c.what === "pin") o.togglePin(c.arg);
        else if (c.what === "taskbar") o.toggleTaskbar(c.arg);
        else if (c.what === "reveal") o.revealFile(c.arg);
        if (!c.keepOpen) done();    // pinning keeps the panel open
    }

    component Label: Text {
        property bool strong: false
        font.family: panel.pal.font
        font.pixelSize: 14
        font.weight: strong ? Font.DemiBold : Font.Normal
        color: panel.pal.text1
        elide: Text.ElideRight
        textFormat: Text.PlainText   // app/file names: never render as HTML
    }
    component DetailButton: Rectangle {
        id: btn
        property string text
        property bool chevron: false
        property bool open: false
        signal clicked()
        width: 122
        height: 34
        radius: 4
        color: btnArea.pressed ? panel.card : btnArea.containsMouse ? panel.pal.tintHover : panel.card
        border.width: 1
        border.color: panel.pal.stroke
        Row {
            anchors.centerIn: parent
            spacing: 8
            Label { anchors.verticalCenter: parent.verticalCenter; text: btn.text }
            Glyph {
                visible: btn.chevron
                anchors.verticalCenter: parent.verticalCenter
                name: btn.open ? "expand_less" : "expand_more"; fallback: btn.open ? "go-up" : "go-down"
                size: 18; wght: 300
                color: panel.pal.text1
                fontAvailable: panel.pal.hasIconFont
            }
        }
        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.clicked()
        }
    }
    // an icon on a small rounded tile, like the Windows search results
    component IconTile: Rectangle {
        property var item
        radius: 6
        color: panel.card
        border.width: 1
        border.color: panel.pal.stroke
        ItemIcon {
            anchors.centerIn: parent
            width: Math.round(parent.width * 0.6); height: width
            item: parent.item
        }
    }
    component ItemIcon: Item {
        property var item
        Kirigami.Icon {
            anchors.fill: parent
            visible: !!parent.item && parent.item.kind !== "action"
            source: parent.item ? (parent.item.icon || (parent.item.kind === "app" ? "application-x-executable"
                                  : parent.item.folder ? "folder" : "text-x-generic")) : ""
            fallback: parent.item && parent.item.kind === "app" ? "application-x-executable" : "text-x-generic"
        }
        Glyph {
            anchors.centerIn: parent
            visible: !!parent.item && parent.item.kind === "action"
            name: parent.item ? (parent.item.glyph || "") : ""
            size: Math.round(parent.width * 0.75); wght: 300
            color: panel.pal.text1
            fontAvailable: panel.pal.hasIconFont
        }
    }

    // a small square button with just a sign on it
    component SignButton: Rectangle {
        id: sign
        property string glyph
        property string fallback
        property int glyphSize: 18
        property color tint: panel.pal.text1
        signal clicked()
        width: 32; height: 32
        radius: 4
        color: signArea.containsMouse ? panel.pal.tintHover : "transparent"
        Glyph {
            anchors.centerIn: parent
            name: sign.glyph; fallback: sign.fallback
            size: sign.glyphSize; wght: 300
            color: sign.tint
            fontAvailable: panel.pal.hasIconFont
        }
        MouseArea {
            id: signArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sign.clicked()
        }
    }
    // one thing to do: a sign and a name (the details pane, the right-click menu)
    component ChoiceRow: Rectangle {
        id: choice
        property var what
        signal clicked()
        height: 40
        radius: 4
        color: choiceArea.containsMouse ? panel.pal.tintHover : "transparent"
        Glyph {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            name: choice.what.glyph
            size: 18; wght: 300
            color: panel.pal.text1
            fontAvailable: panel.pal.hasIconFont
        }
        Label {
            x: 38
            width: parent.width - 46
            anchors.verticalCenter: parent.verticalCenter
            text: choice.what.label
        }
        MouseArea {
            id: choiceArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: choice.clicked()
        }
    }

    // ---- while typing: back, the filter tabs, settings ----
    Item {
        visible: panel.searching
        x: panel.pad
        y: 20
        width: parent.width - 2 * panel.pad
        height: 32
        SignButton {
            id: back
            glyph: "arrow_back"; fallback: "go-previous"
            // back to what showed before you typed, like Windows
            onClicked: panel.box.setQuery("")
        }
        Row {
            anchors.left: back.right
            anchors.leftMargin: 6
            spacing: 4
            Repeater {
                model: panel.tabs
                Rectangle {
                    id: tabChip
                    required property var modelData
                    readonly property bool current: panel.box.tab === modelData.id
                    width: tabText.implicitWidth + 24
                    height: 32
                    radius: 16
                    color: current ? panel.pal.blue : tabArea.containsMouse ? panel.pal.tintHover : panel.card
                    border.width: current ? 0 : 1
                    border.color: panel.pal.stroke
                    Label {
                        id: tabText
                        anchors.centerIn: parent
                        text: tabChip.modelData.label
                        color: tabChip.current ? panel.pal.blueText : panel.pal.text1
                    }
                    MouseArea {
                        id: tabArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: panel.box.tab = tabChip.modelData.id
                    }
                }
            }
        }
        SignButton {
            anchors.right: parent.right
            glyph: "settings"; fallback: "configure"
            onClicked: { const o = panel.owner; panel.done(); if (o) o.openSettingsPage(); }
        }
    }

    // ---- before typing: Recent on the left ----
    Item {
        visible: !panel.searching
        anchors.fill: parent
        Label { x: panel.pad; y: 31; text: "Recent"; strong: true }
        Column {
            x: panel.pad
            y: 59
            Repeater {
                model: panel.homeItems
                Rectangle {
                    id: recentRow
                    required property var modelData
                    required property int index
                    width: panel.listW
                    height: 46
                    radius: 4
                    readonly property bool hovered: recentArea.containsMouse || forget.hovered
                    color: hovered || panel.box.homeSel === index ? panel.pal.tintHover : "transparent"
                    ItemIcon {
                        id: recentIcon
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24
                        item: recentRow.modelData
                    }
                    Label {
                        x: 44
                        width: parent.width - x - (recentRow.hovered ? 40 : 10)
                        anchors.verticalCenter: parent.verticalCenter
                        text: recentRow.modelData.name
                    }
                    MouseArea {
                        id: recentArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) menu.openFor(recentRow.modelData, recentArea, mouse);
                            else panel.box.activate(recentRow.modelData);
                        }
                    }
                    // takes it off the list
                    Rectangle {
                        id: forget
                        readonly property bool hovered: forgetArea.containsMouse
                        visible: recentRow.hovered
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 28; height: 28
                        radius: 4
                        color: hovered ? panel.pal.tintHover : "transparent"
                        Glyph {
                            anchors.centerIn: parent
                            name: "close"; fallback: "window-close"
                            size: 16; wght: 300
                            color: panel.pal.text1
                            fontAvailable: panel.pal.hasIconFont
                        }
                        MouseArea {
                            id: forgetArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: panel.owner.forgetSearch(recentRow.modelData)
                        }
                    }
                }
            }
            Label {
                visible: panel.homeItems.length === 0
                topPadding: 12
                text: "What you open will show up here."
                color: panel.pal.text2
            }
        }

        // ---- Quick searches and Top apps on the right ----
        SignButton {
            x: panel.rightX + panel.detailW - width
            y: 24
            glyph: "more_horiz"; fallback: "overflow-menu"
            onClicked: { const o = panel.owner; panel.done(); if (o) o.openSettingsPage(); }
        }
        Column {
            x: panel.rightX
            y: 31
            width: panel.detailW
            spacing: 12
            Label { visible: quick.visible; text: "Quick searches"; strong: true }
            Rectangle {
                id: quick
                visible: !!panel.owner && panel.owner.quickSearches.length > 0
                width: parent.width
                height: chips.height + 28
                radius: 6
                color: panel.card
                border.width: 1
                border.color: panel.pal.stroke
                Flow {
                    id: chips
                    x: 12
                    y: 14
                    width: parent.width - 24
                    spacing: 9
                    Repeater {
                        model: panel.owner ? panel.owner.quickSearches : []
                        Rectangle {
                            id: chip
                            required property string modelData
                            width: chipText.implicitWidth + 28
                            height: 32
                            radius: 16
                            color: chipArea.containsMouse ? panel.pal.tintHover : panel.card
                            border.width: 1
                            border.color: panel.pal.stroke
                            Label { id: chipText; anchors.centerIn: parent; text: chip.modelData }
                            MouseArea {
                                id: chipArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: panel.box.setQuery(chip.modelData)
                            }
                        }
                    }
                }
            }
            Item { visible: quick.visible; width: 1; height: 4 }
            Label { visible: tiles.count > 0; text: "Top apps"; strong: true }
            Grid {
                columns: 3
                spacing: 8
                Repeater {
                    id: tiles
                    model: panel.owner ? panel.owner.topApps : []
                    Rectangle {
                        id: topApp
                        required property var modelData
                        readonly property var item: ({ kind: "app", id: modelData.id, name: modelData.name, icon: modelData.icon })
                        width: Math.floor((panel.detailW - 16) / 3)
                        height: 93
                        radius: 6
                        color: topArea.containsMouse ? panel.pal.tintHover : panel.card
                        border.width: 1
                        border.color: panel.pal.stroke
                        ItemIcon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 18
                            width: 32; height: 32
                            item: topApp.item
                        }
                        Label {
                            x: 6
                            y: 60
                            width: parent.width - 12
                            horizontalAlignment: Text.AlignHCenter
                            text: topApp.modelData.name
                            font.pixelSize: 12
                        }
                        MouseArea {
                            id: topArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) menu.openFor(topApp.item, topArea, mouse);
                                else panel.box.activate(topApp.item);
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- while typing: results on the left ----
    Item {
        visible: panel.searching
        y: 72
        width: parent.width
        height: parent.height - 72 - 25

        Flickable {
            id: resultsView
            x: panel.pad
            width: panel.listW + 12   // room for the scroll bar beside the rows
            height: parent.height
            contentHeight: resultsCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            QQC2.ScrollBar.vertical: ThinScrollBar { tint: panel.pal.text2 }
            // the arrow keys never leave the selected result out of view
            function reveal(y, h) {
                if (y < contentY) contentY = Math.max(0, y);
                else if (y + h > contentY + height) contentY = y + h - height;
            }
            Column {
                id: resultsCol
                width: panel.listW
                Repeater {
                    model: panel.box.results
                    Column {
                        id: entry
                        required property var modelData
                        required property int index
                        width: panel.listW
                        readonly property bool best: index === 0
                        readonly property bool firstOfGroup: index === 1 || (index > 1 && panel.kindLabel(panel.box.results[index - 1]) !== panel.kindLabel(modelData))
                        readonly property bool isSelected: index === panel.box.selected
                        onIsSelectedChanged: if (isSelected) resultsView.reveal(best ? 0 : y, height)
                        Item { visible: entry.firstOfGroup; width: 1; height: 8 }
                        Item {
                            visible: entry.best || entry.firstOfGroup
                            width: panel.listW
                            height: 40
                            readonly property string jump: entry.best ? "" : panel.tabFor(entry.modelData)
                            Label {
                                x: 5
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.best ? "Best match" : panel.kindLabel(entry.modelData)
                                strong: true
                            }
                            // to that kind's own tab, like Windows
                            SignButton {
                                visible: parent.jump !== "" && panel.box.tab === "all"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                glyph: "chevron_right"; fallback: "go-next"
                                tint: panel.pal.text2
                                onClicked: panel.box.tab = parent.jump
                            }
                        }
                        Rectangle {
                            width: panel.listW
                            height: entry.best ? 52 : 40
                            radius: 4
                            // the selected result (arrow keys) is marked; hovering only
                            // lights a row up, like Windows (it does not select it)
                            color: entry.isSelected ? panel.pal.tintHover : rowArea.containsMouse ? panel.card : "transparent"
                            Rectangle {
                                visible: entry.isSelected
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3; height: 16; radius: 1.5
                                color: panel.pal.blue
                            }
                            IconTile {
                                visible: entry.best
                                x: 11
                                anchors.verticalCenter: parent.verticalCenter
                                width: 38; height: 38
                                item: entry.modelData
                            }
                            ItemIcon {
                                visible: !entry.best
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20; height: 20
                                item: entry.modelData
                            }
                            Column {
                                x: entry.best ? 62 : 46
                                width: parent.width - x - (entry.best ? 10 : 42)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Label { width: parent.width; text: entry.modelData.name }
                                Label {
                                    width: parent.width
                                    visible: entry.best
                                    text: panel.subtitle(entry.modelData)
                                    font.pixelSize: 12
                                    color: panel.pal.text2
                                }
                            }
                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    if (mouse.button === Qt.RightButton) menu.openFor(entry.modelData, rowArea, mouse);
                                    else panel.box.activate(entry.modelData);
                                }
                            }
                            // shows its details on the right without opening it
                            SignButton {
                                visible: !entry.best
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                glyph: "chevron_right"; fallback: "go-next"
                                tint: panel.pal.text2
                                onClicked: panel.box.pick(entry.index)
                            }
                        }
                    }
                }
                Label {
                    visible: panel.box.results.length === 0
                    leftPadding: 5
                    topPadding: 12
                    // (files take a moment: not "no results" until they are in)
                    text: panel.owner && panel.owner.filesPending(panel.box.query) ? "Searching..." : "No results found"
                    color: panel.pal.text2
                }
            }
        }

        // ---- the details of the selected result on the right ----
        Rectangle {
            id: details
            visible: !!panel.current
            x: panel.rightX
            width: panel.detailW
            height: parent.height
            radius: 6
            color: panel.card
            readonly property var choices: panel.choicesFor(panel.current)
            readonly property var options: choices.slice(1).filter(c => !c.task)
            readonly property var tasks: choices.filter(c => !!c.task)
            readonly property bool picture: !!panel.current && panel.current.kind === "file" && !!panel.owner && panel.owner.isPicture(panel.current)
            // Options folds out the rest of the choices; closed again for each result
            property bool optionsOpen: false
            readonly property string shownKey: panel.current ? panel.current.kind + ":" + (panel.current.id || panel.current.url) : ""
            onShownKeyChanged: optionsOpen = false

            Flickable {
                anchors.fill: parent
                contentHeight: detailCol.implicitHeight + 48
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                QQC2.ScrollBar.vertical: ThinScrollBar { tint: panel.pal.text2 }
                Column {
                    id: detailCol
                    x: 24
                    y: 24
                    width: parent.width - 48
                    Label {
                        width: parent.width
                        text: panel.current ? panel.current.name : ""
                        strong: true
                    }
                    Label {
                        width: parent.width
                        topPadding: 3
                        text: panel.typeLabel(panel.current)
                        font.pixelSize: 12
                        color: panel.pal.text2
                    }
                    Item { width: 1; height: 14 }
                    // the picture itself, or the icon
                    Rectangle {
                        width: parent.width
                        height: photo.shown ? Math.min(230, Math.round(width * photo.implicitHeight / Math.max(1, photo.implicitWidth))) : 109
                        radius: 6
                        color: photo.shown ? "transparent" : panel.card
                        border.width: photo.shown ? 0 : 1
                        border.color: panel.pal.stroke
                        Image {
                            id: photo
                            readonly property bool shown: status === Image.Ready
                            anchors.fill: parent
                            visible: shown
                            source: panel.searching && details.picture ? panel.current.url : ""
                            sourceSize.width: 760      // never the full size of a big photo
                            asynchronous: true
                            autoTransform: true
                            fillMode: Image.PreserveAspectFit
                        }
                        ItemIcon {
                            anchors.centerIn: parent
                            visible: !photo.shown
                            width: 64; height: 64
                            item: panel.current
                        }
                    }
                    Item { width: 1; height: 15 }
                    Row {
                        spacing: 4
                        DetailButton {
                            text: "Open"
                            onClicked: panel.box.activate(panel.current)
                        }
                        DetailButton {
                            visible: details.options.length > 0
                            text: "Options"
                            chevron: true
                            open: details.optionsOpen
                            onClicked: details.optionsOpen = !details.optionsOpen
                        }
                    }
                    Item { visible: details.optionsOpen; width: 1; height: 8 }
                    Repeater {
                        model: details.optionsOpen ? details.options : []
                        ChoiceRow {
                            required property var modelData
                            width: detailCol.width
                            what: modelData
                            onClicked: panel.run(modelData, panel.current)
                        }
                    }
                    // the app's own actions ("New window")
                    Label { visible: details.tasks.length > 0; topPadding: 18; bottomPadding: 8; text: "Tasks"; strong: true }
                    Repeater {
                        model: details.tasks
                        ChoiceRow {
                            required property var modelData
                            width: detailCol.width
                            what: modelData
                            onClicked: panel.run(modelData, panel.current)
                        }
                    }
                    // where a file is and when it was changed
                    Label { visible: facts.count > 0; topPadding: 18; bottomPadding: 6; text: "Details"; strong: true }
                    Repeater {
                        id: facts
                        model: {
                            const f = panel.current;
                            if (!f || f.kind !== "file") return [];
                            const l = [];
                            if (f.dir) l.push({ label: "Location", text: f.dir });
                            if (f.changed) l.push({ label: "Last modified", text: new Date(f.changed).toLocaleString(Qt.locale(), Locale.ShortFormat) });
                            return l;
                        }
                        Item {
                            required property var modelData
                            width: detailCol.width
                            height: 40
                            Label { anchors.verticalCenter: parent.verticalCenter; text: parent.modelData.label; color: panel.pal.text2 }
                            Label {
                                x: 124
                                width: parent.width - x
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.text
                                elide: Text.ElideMiddle
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- the right-click menu ----
    // Drawn in the panel: a menu window of its own would take the keyboard
    // from the search box, which ends the search.
    onSearchingChanged: menu.item = null
    onVisibleChanged: menu.item = null
    MouseArea {
        id: menu
        property var item: null
        readonly property var choices: panel.choicesFor(item)
        anchors.fill: parent
        z: 10
        visible: !!item
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        onPressed: item = null
        onWheel: item = null
        function openFor(it, area, mouse) {
            const p = area.mapToItem(panel, mouse.x, mouse.y);
            item = it;
            menuCol.forceLayout();       // its real height, before it is placed
            sheet.x = Math.max(8, Math.min(panel.width - sheet.width - 8, p.x));
            sheet.y = Math.max(8, Math.min(panel.height - sheet.height - 8, p.y));
        }
        Rectangle {
            id: sheet
            width: 230
            height: menuCol.implicitHeight + 8
            radius: 8
            color: panel.pal.dark ? "#2c2c2f" : "#f9f9fb"
            border.width: 1
            border.color: panel.pal.stroke
            Column {
                id: menuCol
                x: 4
                y: 4
                width: parent.width - 8
                Repeater {
                    model: menu.choices
                    ChoiceRow {
                        required property var modelData
                        width: menuCol.width
                        height: 34
                        what: modelData
                        onClicked: { const it = menu.item; menu.item = null; panel.run(modelData, it); }
                    }
                }
            }
        }
    }
}
