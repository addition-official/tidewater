// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Tells when a volume key is pressed or held, also when that changes nothing:
// louder at 100 %, quieter at 0 %. Windows shows its volume popup then too, and
// the volume alone (LiveVolume.qml) can't tell, as it stays the same.
//
// KDE's shortcut service announces every shortcut it runs on D-Bus. The volume
// keys belong to plasma-pa, which registers them under the name "kmix"; going
// by the shortcut also covers volume keys you changed in System Settings.
//
// main.qml loads this file with a Loader, so a Plasma without this D-Bus
// module only loses the popup at the two ends.
import QtQuick
import org.kde.plasma.workspace.dbus as DBus

DBus.SignalWatcher {
    id: keys
    signal pressed()
    // the speakers' shortcuts, not the microphone's
    readonly property var names: ["increase_volume", "decrease_volume",
        "increase_volume_small", "decrease_volume_small", "mute"]
    function check(name) {
        if (names.indexOf(String(name)) >= 0)
            pressed();
    }

    busType: DBus.BusType.Session
    service: "org.kde.kglobalaccel"
    path: "/component/kmix"
    iface: "org.kde.kglobalaccel.Component"
    // called by the watcher: "dbus" and the D-Bus signal's name
    function dbusglobalShortcutPressed(component, name, time) { check(name); }
    function dbusglobalShortcutRepeated(component, name, time) { check(name); }
    // not needed, but without it every key release logs a warning
    function dbusglobalShortcutReleased(component, name, time) {}
}
