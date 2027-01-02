// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Plasma desktop script: builds the panel from the Tidewater widgets, in the
// Tidewater arrangement. install.sh fills in:
//   __STYLE__    full (default), floating, or islands
//   __SCREENS__  primary or all
var STYLE = "__STYLE__";
var SCREENS = "__SCREENS__";
var P = "tidewater";

// Out with the old panels (install.sh has already backed them up), but only on
// the screens we are about to build on: other monitors keep their panels.
panels().forEach(function (p) {
    // (and every bar of Tidewater's own: "--primary" left monitor 2's there)
    var ours = p.widgets().some(function (w) { return w.type.indexOf("tidewater.") === 0; });
    if (SCREENS === "all" || p.screen === 0 || ours) p.remove();
});

// Plasma puts a script-made panel on whichever monitor KWin calls "active"
// (where the mouse is), so pin each one explicitly. Screen 0 is the primary.
var targetScreen = 0;

function makePanel(align, fit) {
    var p = new Panel;
    p.screen = targetScreen;
    p.location = "bottom";
    p.height = 52;                        // bar thickness
    p.floating = STYLE !== "full";
    p.hiding = "none";
    p.lengthMode = fit ? "fit" : "fill";
    p.alignment = align;
    return p;
}

// KEEP (added by install.sh) holds settings carried over from the old panel:
// { "<plugin id>": { "<key>": "<value>" or ["list", "items"] } }
// Lists (pinned apps) must stay arrays: a comma-joined string would be stored
// as a single item.
if (typeof KEEP === "undefined") var KEEP = {};
if (typeof PREV_STYLE === "undefined") var PREV_STYLE = "";

function add(panel, plugin) {
    var w = panel.addWidget(plugin);
    if (!w) {
        print("tidewater: Plasma couldn't find the widget " + plugin);
        return null;
    }
    var saved = KEEP[plugin];
    if (w && saved) {
        w.currentConfigGroup = ["General"];
        for (var k in saved) w.writeConfig(k, saved[k]);
    }
    return w;
}

function spacer(panel) {
    var w = add(panel, "org.kde.plasma.panelspacer");
    if (!w) return;
    w.currentConfigGroup = ["General"];
    w.writeConfig("expanding", true);
}

function left(panel) {
    // The start widget keeps Tidewater's settings (see shared/Settings.qml).
    var s = add(panel, P + ".start");
    if (s) {
        s.currentConfigGroup = ["General"];
        // The taskbar fills the bar, so icons can sit left or center, except
        // with islands (its own small panel). A rebuild in a non-islands style
        // keeps the "fill the bar" choice carried over from the settings page;
        // switching to or from islands sets it to what that style needs.
        var kept = KEEP[P + ".start"] && KEEP[P + ".start"].expand !== undefined;
        var sameKind = PREV_STYLE !== "" && (PREV_STYLE === "islands") === (STYLE === "islands");
        if (STYLE === "islands" || !kept || !sameKind)
            s.writeConfig("expand", STYLE !== "islands");
        // Saved now: newer than any other start widget's settings, so these
        // (carried over from the old panel) are the ones every widget uses.
        s.writeConfig("settingsRev", String(Date.now()));
    }
    add(panel, P + ".search");
    add(panel, P + ".taskview");
    add(panel, P + ".divider");
    add(panel, P + ".workspaces");
}

function middle(panel, expand) {
    var t = add(panel, P + ".tasks");
    if (!t) return;
    t.currentConfigGroup = ["General"];
    // fills the bar, so icons can sit left or center (now a Tidewater setting,
    // kept by the start widget: this copy is only for older versions)
    t.writeConfig("expand", expand);
}

function right(panel) {
    // tidy-tray.sh takes Plasma's own network/volume/Bluetooth/bell icons
    // out of this tray afterwards.
    add(panel, "org.kde.plasma.systemtray");
    add(panel, P + ".divider");
    add(panel, P + ".status");             // network / bluetooth / volume + quick settings
    add(panel, P + ".clock");
    add(panel, P + ".notifications");
    add(panel, P + ".power");
}

function build() {
    if (STYLE === "islands") {
        var l = makePanel("left", true);   left(l);
        var m = makePanel("center", true); middle(m, false);
        var r = makePanel("right", true);  right(r);
    } else {
        var bar = makePanel("center", false);
        left(bar);
        middle(bar, true);
        right(bar);
    }
}

var count = SCREENS === "all" ? screenCount : 1;
for (var s = 0; s < count; s++) {
    targetScreen = s;
    build();
}
