// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Search: a pill or icon that opens the start menu ready to type, or a
// search box like Windows' that you type into right on the taskbar, with the
// results in a panel above it -- part of Tidewater.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import "common"
// ~/.local/share/tidewater/qml (install.sh puts it there): Tidewater's
// settings, shared by every Tidewater widget.
import "../../../../../tidewater/qml"

PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    // Search turned off in Tidewater's settings: hidden from the panel
    // altogether (a widget with no size still gets the panel's gap on each
    // side). Set by hand, not bound: typing in the box changes the status too.
    readonly property bool turnedOff: Settings.searchStyle === "hidden"
    onTurnedOffChanged: Plasmoid.status = turnedOff ? PlasmaCore.Types.HiddenStatus : PlasmaCore.Types.PassiveStatus
    Component.onCompleted: if (turnedOff) Plasmoid.status = PlasmaCore.Types.HiddenStatus
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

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

    Palette { id: design }
    Exec { id: exec }
    // The search is the widget itself, never a Plasma popup: with a popup
    // (even an empty one) Plasma opened it, and gave it the keyboard, whenever
    // the widget was activated by a key.
    // no tooltip on the search box, like Windows (it would also sit over the
    // results while you type); the plain button keeps "Search"
    toolTipMainText: Settings.searchStyle === "bar" ? "" : "Search"
    toolTipSubText: ""       // else Plasma shows the widget's description
    // Win+S (windows-like/windows-like.py sets the key)
    Connections {
        target: Plasmoid
        function onActivated() {
            const c = root.fullRepresentationItem;
            if (c) Qt.callLater(c.toggle);
        }
    }

    fullRepresentation: Item {
        PanelPlace {}   // popups open at the right place (common/PanelPlace.qml)
        // Hidden in Tidewater's settings: no size and nothing drawn, so the
        // panel closes up around it (Plasma's own Remove still works too).
        // "visible" goes on the content, not on this item: Plasma sets this
        // item's visible itself when it shows the widget.
        readonly property bool shown: Settings.searchStyle !== "hidden"
        readonly property bool bar: Settings.searchStyle === "bar"
        readonly property real w: bar ? searchBar.width : item.implicitWidth
        Layout.minimumWidth: shown ? w : 0
        Layout.preferredWidth: shown ? w : 0
        Layout.maximumWidth: shown ? w : 0
        Layout.fillHeight: true
        // Open the start menu ready to type in, like the search on Windows;
        // KRunner if there is no Tidewater start button.
        function open() {
            if (!Settings.openStartSearch(Plasmoid.containment ? Plasmoid.containment.screen : -1))
                exec.run("busctl --user call org.kde.krunner /App org.kde.krunner.App display");
        }

        BarButton {
            id: item
            visible: parent.shown && !parent.bar
            anchors.centerIn: parent
            pal: design
            // a pill with "Search", like Windows; just the icon has no frame
            // until hovered
            filled: Settings.searchStyle === "full"
            glyph: "search"
            svg: "search"     // the user's own magnifier (common/Glyph.qml)
            fallback: "search"
            // "full": the icon and "Search"; "icon": just the icon
            text: Settings.searchStyle === "full" ? "Search" : ""
            onClicked: parent.open()
        }

        // ---- "bar": a search box you type into, like the one on Windows ----------
        // While you type, the panel takes keyboard input (Plasma's "accepting
        // input" status) and the results show in a panel above the box. That
        // panel never takes the keyboard, so the typing stays in the box. The
        // search itself (apps, files, actions) and opening a result are the
        // start widget's, the same as in the start menu.
        readonly property var owner: Settings.searchOwner(Plasmoid.containment ? Plasmoid.containment.screen : -1)
        property string query: ""
        property int selected: 0
        // the selected result itself: file results come in a little later and
        // can move it, and Enter must still open the one you picked
        property string picked: ""
        function pick(i) { selected = i; picked = i > 0 && owner ? owner.resultKey(results[i]) : ""; }
        onResultsChanged: selected = picked && owner ? Math.max(0, results.findIndex(r => owner.resultKey(r) === picked)) : 0
        property bool showPanel: false   // a moment after typing starts (see startTyping)
        property bool typing: false      // between startTyping() and stopTyping()
        property string tab: "all"       // the panel's filter (common/SearchPanel.qml)
        onTabChanged: pick(0)
        readonly property var results: owner && query.trim().length > 0 ? owner.searchIn(query, tab) : []
        // before you type, the arrow keys go through the Recent list (-1: none)
        property int homeSel: -1
        function move(step) {
            if (query.trim().length > 0)
                pick(Math.max(0, Math.min(results.length - 1, selected + step)));
            else
                homeSel = Math.max(-1, Math.min(list.homeItems.length - 1, homeSel + step));
        }
        function enter() {
            if (query.trim().length > 0) activate(results[selected]);
            else if (homeSel >= 0) activate(list.homeItems[homeSel]);
        }
        // the panel's back arrow, and a Quick search
        function setQuery(t) {
            tab = "all";
            field.text = t;
            field.cursorPosition = t.length;
            field.forceActiveFocus();
        }
        function toggle() {
            if (!bar) open();
            else if (typing) stopTyping(true);
            else if (owner) startTyping();
            else open();
        }
        function startTyping() {
            homeSel = -1;
            if (owner) { owner.py("apps"); owner.py("recent"); owner.checkHistory(); }     // anything new
            resultsPopup.place();          // in place before it shows (no flash)
            Settings.searchStarted(searchBar.parent);  // a search box on another monitor stops
            typing = true;
            Plasmoid.status = PlasmaCore.Types.AcceptingInputStatus;
            field.forceActiveFocus();
            Qt.callLater(() => field.forceActiveFocus());   // after the panel takes the keyboard
            // the keyboard first, then the panel: drawing it takes a moment,
            // in which the first letters would go to the window behind
            Qt.callLater(() => { showPanel = typing; });
        }
        // The box lets go of the keyboard: to the panel itself, not to Plasma's
        // wrapper around this widget (that would hand it straight back).
        function dropFocus() {
            const win = searchBar.Window.window;
            if (win && win.contentItem) win.contentItem.forceActiveFocus();
            field.focus = false;
        }
        // Ends the typing. `goBack` (Escape): the window you were in before
        // gets the keyboard back. Otherwise (you clicked something, or opened
        // a result) nothing is handed back: Plasma would otherwise bring back
        // the old window on top of what you just clicked or opened.
        function stopTyping(goBack) {
            typing = false;
            showPanel = false;
            tab = "all";
            field.text = "";
            dropFocus();
            if (!goBack)
                Plasmoid.status = PlasmaCore.Types.ActiveStatus;   // forgets the old window
            Plasmoid.status = root.turnedOff ? PlasmaCore.Types.HiddenStatus : PlasmaCore.Types.PassiveStatus;
        }
        // the search style changed while typing: end it
        onBarChanged: if (!bar && typing) stopTyping(false)
        onShownChanged: if (!shown && typing) stopTyping(false)
        Connections {
            target: Settings
            function onSearchStarted(box) {
                if (box !== searchBar.parent && searchBar.parent.typing)
                    searchBar.parent.stopTyping(false);
            }
        }
        function activate(item) {
            if (!item || !owner) return;
            owner.openResult(item);
            stopTyping(false);
        }

        // A click anywhere else on the taskbar ends the typing, like Windows.
        // (Clicking empty space or another widget's button does not move the
        // keyboard, so the box would not notice.) While typing, this lies
        // over the whole panel, ends the typing on a press outside the box,
        // and lets the press through to whatever is underneath.
        Item {
            id: clickCatcher
            readonly property Item panelRoot: searchBar.Window.window ? searchBar.Window.window.contentItem : null
            parent: searchBar.parent.typing && panelRoot ? panelRoot : searchBar.parent
            anchors.fill: parent
            z: 100000
            visible: searchBar.parent.typing
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: mouse => {
                    const p = mapToItem(searchBar, mouse.x, mouse.y);
                    if (!searchBar.contains(p))
                        searchBar.parent.stopTyping(false);
                    else if (mouse.button === Qt.RightButton)
                        return;     // Qt's own menu would take the keyboard and end the search
                    mouse.accepted = false;      // the press goes on to what is underneath
                }
            }
        }

        Rectangle {
            id: searchBar
            visible: parent.shown && parent.bar
            anchors.centerIn: parent
            width: Math.round(220 * design.unit)
            height: Math.max(22, Math.round(44 * design.unit))
            radius: height / 2
            // typing, like Windows: darker, a grey outline and a blue
            // magnifier (no blue outline)
            color: searchBar.parent.typing ? (design.dark ? Qt.rgba(0, 0, 0, 0.3) : Qt.rgba(1, 1, 1, 1))
                 : design.dark ? Qt.rgba(1, 1, 1, barArea.containsMouse ? 0.11 : 0.07)
                               : Qt.rgba(1, 1, 1, barArea.containsMouse ? 0.95 : 0.75)
            border.width: 1
            border.color: searchBar.parent.typing ? design.alpha(design.fg, 0.28) : design.stroke
            Behavior on color { ColorAnimation { duration: 120 } }
            Glyph {
                id: lens
                x: Math.round(searchBar.height * 0.42)
                anchors.verticalCenter: parent.verticalCenter
                name: "search"; svg: "search"; fallback: "search"
                size: Math.max(14, Math.round(18 * design.unit))
                color: searchBar.parent.typing ? design.blue : design.fg
                fontAvailable: design.hasIconFont
            }
            QQC2.TextField {
                id: field
                anchors.left: lens.right
                anchors.leftMargin: Math.round(6 * design.unit)
                anchors.right: parent.right
                anchors.rightMargin: Math.round(searchBar.height * 0.4)
                anchors.verticalCenter: parent.verticalCenter
                background: null
                // off until you type: a right click on the box gets the panel's
                // menu, not a text menu squeezed into the taskbar
                enabled: searchBar.parent.typing
                // Only takes the keyboard while you are searching. Plasma hands
                // the keyboard to the first text box it finds in the panel
                // (when the panel gets it, and when this widget lets go of it),
                // which left a blinking cursor here while you typed elsewhere.
                activeFocusOnTab: false
                cursorVisible: activeFocus && searchBar.parent.typing
                color: design.text1
                selectionColor: design.blue
                selectedTextColor: design.blueText
                font.family: design.font
                font.pixelSize: Math.max(12, Math.round(14 * Math.min(1, Math.max(0.85, design.unit))))
                // gone once the box is clicked, like Windows (an empty box, the cursor)
                placeholderText: searchBar.parent.typing ? "" : "Search"
                placeholderTextColor: design.mut
                onTextChanged: {
                    const box = searchBar.parent;
                    box.query = text;
                    box.pick(0);
                    box.homeSel = -1;
                    if (box.owner) box.owner.searchFiles(text);
                }
                // Lost the keyboard: clicked somewhere else, so stop typing. Not
                // when the results panel got it (handed back, see below).
                onActiveFocusChanged: if (activeFocus && !searchBar.parent.typing) {
                    // given the keyboard without being clicked: pass it on
                    Qt.callLater(searchBar.parent.dropFocus);
                } else if (!activeFocus) Qt.callLater(() => {
                    if (!field.activeFocus && !resultsPopup.active && searchBar.parent.typing)
                        searchBar.parent.stopTyping(false);
                })
                // (Tab would move the keyboard out of the box and end the search)
                Keys.onTabPressed: searchBar.parent.move(1)
                Keys.onBacktabPressed: searchBar.parent.move(-1)
                Keys.onDownPressed: searchBar.parent.move(1)
                Keys.onUpPressed: searchBar.parent.move(-1)
                Keys.onReturnPressed: searchBar.parent.enter()
                Keys.onEnterPressed: searchBar.parent.enter()
                Keys.onEscapePressed: searchBar.parent.stopTyping(true)
                // the rest of the best match's name after what you typed, like
                // Windows; the right arrow takes it, Enter opens it anyway
                Keys.onRightPressed: event => {
                    if (ghost.visible) searchBar.parent.setQuery(text + ghost.text);
                    else event.accepted = false;
                }
                Text {
                    id: ghost
                    x: field.cursorRectangle.x + 1
                    y: field.cursorRectangle.y
                    width: Math.max(0, field.width - x)
                    visible: text.length > 0 && field.cursorPosition === field.length
                    text: searchBar.parent.owner ? searchBar.parent.owner.completion(field.text, searchBar.parent.results) : ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font: field.font
                    color: design.mut
                }
            }
            // Until you are typing, a click anywhere on the box (above the text
            // field) starts typing: the panel has to be asked for the keyboard.
            MouseArea {
                id: barArea
                anchors.fill: parent
                enabled: !searchBar.parent.typing
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                onPressed: {
                    if (searchBar.parent.owner) searchBar.parent.startTyping();
                    else searchBar.parent.open();     // no start button: KRunner
                }
            }
        }

        // ---- the results, above the box ----
        PlasmaCore.Dialog {
            id: resultsPopup
            // the same kind of window as the taskbar's preview card: it takes
            // clicks but not the keyboard
            type: PlasmaCore.Dialog.Tooltip
            flags: Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
            location: PlasmaCore.Types.Floating
            backgroundHints: PlasmaCore.Dialog.StandardBackground
            visible: searchBar.visible && searchBar.parent.showPanel
            // The results never take the keyboard (Plasma gives this kind of
            // window no focus). If some window system did, hand it back.
            onActiveChanged: if (active) {
                searchBar.Window.window.requestActivate();
                field.forceActiveFocus();
            }
            onVisibleChanged: if (visible) Qt.callLater(place)
            onWidthChanged: if (visible) place()
            onHeightChanged: if (visible) place()
            // Like Windows: 832 x 865 (less on a smaller screen), 12 from the
            // taskbar, its left edge lined up with the box, kept on the
            // panel's monitor
            readonly property int edges: margins ? margins.top + margins.bottom : 0
            readonly property int sides: margins ? margins.left + margins.right : 0
            property int room: 865
            function place() {
                const g = Plasmoid.containment.screenGeometry;
                const p = searchBar.mapToGlobal(0, 0);
                const inPanel = searchBar.mapToItem(null, 0, 0);
                const win = searchBar.Window.window;
                const top = Plasmoid.location === PlasmaCore.Types.TopEdge;
                const barTop = p.y - inPanel.y;
                const barBottom = barTop + (win ? win.height : searchBar.height);
                room = Math.min(865, (top ? g.y + g.height - barBottom : barTop - g.y) - 24);
                x = Math.max(g.x + 8, Math.min(g.x + g.width - 832 - 8, Math.round(p.x)));
                y = Math.round(top ? barBottom + 12 : barTop - 12 - room);
            }

            mainItem: SearchPanel {
                id: list
                box: searchBar.parent
                pal: design
                width: 832 - resultsPopup.sides
                height: resultsPopup.room - resultsPopup.edges
            }
        }
    }
}
