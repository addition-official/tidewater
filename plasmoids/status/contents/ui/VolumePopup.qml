// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// The Windows 11 style volume popup: a small card at the bottom of the main
// monitor, just above the panel. It shows whenever the volume or mute changes
// (volume keys, a knob, headset buttons), except for changes made with
// Tidewater's own slider and scrolling, and on every press of a volume key,
// also at 0 % and 100 % where nothing changes. It takes no clicks and goes away on
// its own.
//
// The level comes live from Plasma's volume module (LiveVolume.qml), so the
// card always shows the real volume, as fast as it changes, and keeps working
// after sleep. Plasma's own popup is switched off while this one is on (see
// main.qml and helper.sh plasma-osd), so only one shows.
import QtQuick
import org.kde.plasma.core as PlasmaCore
import "common"

Item {
    id: popup
    required property var pal
    // the main monitor's geometry, and the part of it the panels leave free
    // (relative to the monitor), both from the panel this widget sits in
    property rect screenGeometry
    property rect freeArea
    // The panel's own window, and whether the panel is at the bottom: where
    // the card goes is worked out from these (see place)
    property var panelWindow: null
    property bool panelAtBottom: true
    // the panel's monitor as Qt has it (main.qml reads it with the Screen
    // attached property on the widget in the panel), in global coordinates
    property rect qtScreen
    property bool showNumber: false
    property bool active: true
    property var live: null              // LiveVolume.qml, or null
    // Tidewater's own slider and scrolling set this, so their changes don't
    // show the card (you are already looking at the level)
    property double quietUntil: 0

    readonly property int vol: live ? live.percent : -1
    readonly property bool muted: live ? live.muted : false
    readonly property var sink: live ? live.sink : null

    // A different output (headphones plugged in) or the sound server just
    // (re)connecting, e.g. at login or after sleep: that isn't you changing
    // the volume, so the next moment doesn't count.
    property double switched: 0
    onSinkChanged: switched = Date.now()
    onLiveChanged: switched = Date.now()

    // The card's window exists only while the card shows: made fresh each
    // time, gone when it hides. A window kept from before a monitor change
    // (a different scale, a monitor switched off and on) never showed again:
    // seen on Plasma 6.6.7, where after changing a monitor to 125 % the card
    // was gone until Plasma restarted.
    readonly property var card: cardLoader.item
    property bool showing: false

    function changed() {
        const now = Date.now();
        if (now < quietUntil || now - switched < 500)
            return;
        show();
    }
    // Also called for every press of a volume key (VolumeKeys.qml): at 0 % and
    // 100 % the volume may not change, and Windows shows the popup all the same.
    function show() {
        if (!active || vol < 0)
            return;
        if (!showing)
            showing = true;              // the window is made, then shown (onLoaded)
        else if (card && !card.visible) {
            place();
            card.visible = true;
        }
        hideTimer.restart();
    }
    onVolChanged: changed()
    onMutedChanged: changed()

    // The monitor comes from Qt (the screen the panel's window is on) and the
    // panel's height from its window: the area Plasma reports for the panel's
    // monitor (screenGeometry, freeArea) stays out of date for a while after a
    // monitor change (seen on Plasma 6.6.7: after a scale change it still had
    // the old size seconds later, and the card landed in the wrong place or
    // off the screen). Plasma's area is only the fallback.
    function place() {
        if (!card)
            return;
        const scr = qtScreen;
        let g, bottom;
        if (scr.width > 0 && scr.height > 0) {
            g = scr;
            // above a panel at the bottom; else near the bottom of the screen
            const bar = panelWindow ? Math.min(panelWindow.height, g.height / 3) : 56;
            bottom = panelAtBottom ? g.y + g.height - bar : g.y + g.height - 56;
        } else {
            g = screenGeometry;
            const free = freeArea;
            bottom = free.height > 0 ? g.y + free.y + free.height : g.y + g.height - 56;
        }
        card.x = Math.round(g.x + (g.width - card.width) / 2);
        card.y = Math.round(bottom - card.height - 12);
    }

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: {
            if (popup.card) popup.card.visible = false;
            popup.showing = false;
        }
    }
    onActiveChanged: if (!active) {
        hideTimer.stop();
        if (card) card.visible = false;
        showing = false;
    }

    function glyphFor(v, m) {
        if (m || v <= 0)
            return "volume_off";
        if (v <= 25)
            return "volume_mute";
        if (v <= 75)
            return "volume_down";
        return "volume_up";
    }

    // Plasma's popup frame (the same kind the taskbar previews use), so it has
    // the theme's rounded corners, shadow and blur. A tooltip-type window
    // stays above full-screen video, like the Windows one.
    Loader {
        id: cardLoader
        active: popup.showing
        sourceComponent: cardComponent
        onLoaded: {
            popup.place();
            item.visible = true;
        }
    }
    Component {
        id: cardComponent
    PlasmaCore.Dialog {
        type: PlasmaCore.Dialog.Tooltip
        location: PlasmaCore.Types.Floating
        flags: Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        backgroundHints: PlasmaCore.Dialog.StandardBackground
        visible: false
        // keep it centered when it changes size (the number turned on or off)
        onWidthChanged: if (visible)
            popup.place()

        mainItem: Item {
            width: content.width
            height: content.height

            Row {
                id: content
                height: 44
                leftPadding: 14
                rightPadding: popup.showNumber ? 14 : 18
                spacing: 14

                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    name: popup.glyphFor(popup.vol, popup.muted)
                    fallback: popup.muted || popup.vol <= 0 ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"
                    size: 20
                    color: popup.pal.fg
                    fontAvailable: popup.pal.hasIconFont
                }
                // the level, like the quick settings slider (no handle: it
                // can't be dragged); grayed out while muted
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 120
                    height: 4
                    radius: 2
                    color: popup.pal.alpha(popup.pal.fg, 0.2)
                    // drawn at the new level at once: an animation here would
                    // restart on every step of a fast knob and always trail behind
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(100, popup.vol)) / 100
                        height: parent.height
                        radius: parent.radius
                        color: popup.muted ? popup.pal.mut : popup.pal.acc
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: popup.showNumber
                    width: 28        // room for "100", so the card doesn't jump
                    horizontalAlignment: Text.AlignRight
                    text: Math.max(0, popup.vol)
                    color: popup.pal.fg
                    font.family: popup.pal.font
                    font.pixelSize: 14
                    font.features: ({ "tnum": 1 })
                }
            }
        }
    }
    }
}
