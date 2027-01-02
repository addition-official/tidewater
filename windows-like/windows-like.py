#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 addition-official
"""Turns off things Plasma and KWin do by themselves that Windows never does,
and gives the Windows key shortcuts their Windows meaning.

    windows-like.py apply            (install.sh) what hasn't been done yet
    windows-like.py apply --panel    also after the panel was built anew
    windows-like.py remove           (uninstall.sh) put everything back

Each change is made once and written down with the old value. So a later
update never undoes a choice you made in System Settings since, and uninstalling
only puts back what still has the value set here. Something you had already set
yourself is left alone.
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
DATA = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
STATE = os.path.join(DATA, "tidewater", "windows-like.json")
SCRIPT = "tidewater-keys"

# file, groups, key, type, value
SETTINGS = [
    # the top left corner of the screen opened the overview
    ("kwinrc", ["Effect-overview"], "BorderActivate", "", "9"),
    # right- and middle-clicking Maximize stretched the window one way only
    ("kwinrc", ["Windows"], "MaximizeButtonRightClickCommand", "", "Nothing"),
    ("kwinrc", ["Windows"], "MaximizeButtonMiddleClickCommand", "", "Nothing"),
    # shaking the mouse blew the cursor up
    ("kwinrc", ["Plugins"], "shakecursorEnabled", "bool", "false"),
    # the mouse got stuck for a moment between two monitors
    ("kwinrc", ["EdgeBarrier"], "EdgeBarrier", "", "0"),
    ("kwinrc", ["EdgeBarrier"], "CornerBarrier", "bool", "false"),
    # an app's icon bounced beside the cursor while it started
    ("klaunchrc", ["FeedbackStyle"], "BusyCursor", "bool", "false"),
    # every other window vanished while Alt+Tab was open
    ("kwinrc", ["TabBox"], "HighlightWindows", "bool", "false"),
    # typing on the empty desktop opened KRunner at the top of the screen
    ("krunnerrc", ["General"], "ActivateWhenTypingOnDesktop", "bool", "false"),
]

META = 0x10000000
UP, DOWN = 0x01000013, 0x01000015
# component, action, key: Plasma's own use of a key that means something else on
# Windows. Only that key is taken away; any other key of the action stays.
FREE = [
    ("kwin", "Window Quick Tile Top", META | UP),
    ("kwin", "Window Quick Tile Bottom", META | DOWN),
    ("plasmashell", "manage activities", META | ord("Q")),
    ("plasmashell", "next activity", META | ord("A")),
]
# the panel's widgets: quick settings, and the calendar with the notifications
# and search
WIDGET_KEYS = {"tidewater.status": "Meta+A", "tidewater.clock": "Meta+N", "tidewater.search": "Meta+S"}


def run(*cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout.rstrip("\n") if r.returncode == 0 else None


def groups(names):
    return [x for g in names for x in ("--group", g)]


UNSET = "\x1eunset"


def read(file, names, key):
    """The value you have set, or None when it is at its default."""
    v = run("kreadconfig6", "--file", file, *groups(names), "--key", key, "--default", UNSET)
    return None if v is None or v == UNSET else v


def write(file, names, key, kind, value):
    cmd = ["kwriteconfig6", "--notify", "--file", file, *groups(names), "--key", key]
    if value is None:
        run(*cmd, "--delete")
    else:
        run(*cmd, *(["--type", kind] if kind else []), value)


def bus(service, path, iface, method, *args):
    return run("busctl", "--user", "call", service, path, iface, method, *args)


def accel(method, *args):
    return bus("org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel", method, *args)


def keys_of(component, action):
    """Its shortcuts, each a list of four numbers; None if it can't be asked."""
    o = accel("shortcutKeys", "as", "4", component, action, "", "")
    if not o or not o.startswith("a(ai) "):
        return None
    n = [int(x) for x in re.findall(r"-?\d+", o[6:])]
    out, i = [], 1
    for _ in range(n[0] if n else 0):
        size = n[i]
        out.append(n[i + 1:i + 1 + size])
        i += 1 + size
    return out


def set_keys(component, action, keys):
    keys = keys or [[0, 0, 0, 0]]
    flat = [str(len(keys))]
    for k in keys:
        flat += [str(len(k))] + [str(x) for x in k]
    accel("setForeignShortcutKeys", "asa(ai)", "4", component, action, "", "", *flat)


def reconfigure():
    bus("org.kde.KWin", "/KWin", "org.kde.KWin", "reconfigure")


def load():
    try:
        with open(STATE, encoding="utf-8") as f:
            s = json.load(f)
        return s if isinstance(s, dict) else {}
    except (OSError, ValueError):
        return {}


def save(state):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    tmp = STATE + ".new"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=1)
    os.replace(tmp, STATE)


def script_keys():
    """(Re)installs the KWin script and has KWin load this version."""
    src = os.path.join(HERE, SCRIPT)
    run("kpackagetool6", "-t", "KWin/Script", "-r", SCRIPT)
    if run("kpackagetool6", "-t", "KWin/Script", "-i", src) is None:
        return False
    write("kwinrc", ["Plugins"], SCRIPT + "Enabled", "bool", "true")
    bus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", SCRIPT)
    return True


def free_widget_keys(all_of_them):
    """Takes the keys from widgets that are gone (a rebuilt panel has new ones;
    Plasma keeps a removed widget's key), or from every widget."""
    ids = bus("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript", "s",
              "for (const p of panels()) for (const w of p.widgets()) print('<' + w.id + '>');") or ""
    there = set(re.findall(r"<(\d+)>", ids))
    if not ids and not all_of_them:
        return                  # Plasma can't say which widgets exist
    for key in WIDGET_KEYS.values():
        owner = accel("actionList", "(ai)", "4", str(META | ord(key[-1])), "0", "0", "0") or ""
        for n in re.findall(r'"activate widget (\d+)"', owner):
            if all_of_them or n not in there:
                accel("unregister", "ss", "plasmashell", "activate widget " + n)


def widget_keys():
    js = ("const K = %s; for (const p of panels()) for (const w of p.widgets()) {"
          " const k = K[w.type]; if (k && !w.globalShortcut) { w.globalShortcut = k; delete K[w.type]; } }"
          % json.dumps(WIDGET_KEYS))
    return bus("org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell", "evaluateScript", "s", js) is not None


def apply(panel):
    state = load()
    settings, freed = state.setdefault("settings", {}), state.setdefault("keys", {})
    for file, names, key, kind, value in SETTINGS:
        ident = "/".join([file, *names, key])
        if ident in settings:
            continue
        old = read(file, names, key)
        settings[ident] = {"old": old, "changed": old is None}
        if old is None:
            save(state)         # written down before it is changed
            write(file, names, key, kind, value)
    for component, action, key in FREE:
        ident = component + "/" + action
        if ident in freed:
            continue
        old = keys_of(component, action)
        if old is None:
            continue            # can't be asked now: next time
        mine = [k for k in old if k and k[0] == key]
        freed[ident] = {"old": old, "changed": bool(mine)}
        if mine:
            save(state)
            set_keys(component, action, [k for k in old if k not in mine])
    state["script"] = script_keys()
    save(state)
    bus("org.kde.KWin", "/Effects", "org.kde.kwin.Effects", "unloadEffect", "s", "shakecursor")
    reconfigure()
    # (by version: a key added later reaches panels that are already there)
    if panel or state.get("widgets") != len(WIDGET_KEYS):
        free_widget_keys(False)
        state["widgets"] = len(WIDGET_KEYS) if widget_keys() else 0
    save(state)


def remove():
    state = load()
    for file, names, key, kind, value in SETTINGS:
        was = state.get("settings", {}).get("/".join([file, *names, key]))
        if was and was.get("changed") and read(file, names, key) == value:
            write(file, names, key, kind, was.get("old"))
    write("kwinrc", ["Plugins"], SCRIPT + "Enabled", "bool", None)
    bus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting", "unloadScript", "s", SCRIPT)
    run("kpackagetool6", "-t", "KWin/Script", "-r", SCRIPT)
    # the script's keys go before Plasma's own get theirs back
    for name in ("Up", "Down", "Minimize All", "Restore All"):
        accel("unregister", "ss", "kwin", "Tidewater " + name)
    free_widget_keys(True)
    # the Alt+Tab switcher's stand-ins (takeTab in its main.qml)
    for name in ("Walk Through Windows", "Walk Through Windows (Reverse)",
                 "Walk Through Windows of Current Application", "Walk Through Windows of Current Application (Reverse)"):
        accel("unregister", "ss", "tidewater-alttab", name)
    for component, action, key in FREE:
        was = state.get("keys", {}).get(component + "/" + action)
        if was and was.get("changed"):
            now = keys_of(component, action)
            if now is not None and not any(k and k[0] for k in now):
                set_keys(component, action, was["old"])
    reconfigure()
    try:
        os.remove(STATE)
    except OSError:
        pass


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "apply":
        apply("--panel" in sys.argv)
    elif what == "remove":
        remove()
    else:
        sys.exit("usage: windows-like.py apply [--panel] | remove")
