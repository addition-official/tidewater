// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 addition-official
// Runs a shell command without blocking (Plasma's executable data engine).
import QtQuick
import org.kde.plasma.plasma5support as P5Support

QtObject {
    id: root
    // cmd is always the command as it was passed to run() or start().
    signal finished(string cmd, string stdout, int code)

    property var busy: ({})     // command -> how many runs of it are going
    property var again: ({})    // command -> true when one more run is wanted

    // ---- source names ----------------------------------------------
    // The engine keeps a finished source around for a moment and hands its old
    // result back to anyone who connects to the same name again. So a run gets
    // a name nobody else is using: the command plus a shell comment
    // (" #tw<tag>.<n>"), which the shell ignores.
    //
    // A DataSource never forgets a source name: its data map keeps one entry
    // for every name it ever heard of (also other widgets' runs, since all of
    // them share the engine), and each new name rebuilds that whole map. With
    // a new name for every run this made plasmashell slower and slower the
    // longer it ran. So names are reused: <n> is the lowest number not in use
    // right now, which keeps it to one or two names per command. A name is in
    // use from its run until the engine has dropped it, so a reused name
    // always starts a fresh run.
    readonly property string tag: Math.random().toString(36).substring(2, 8)
    property var used: ({})     // source name -> the DataSource that runs it
    function nameFor(cmd) {
        for (let n = 0; ; ++n) {
            const name = cmd + " #tw" + tag + "." + n;
            if (!used[name])
                return name;
        }
    }

    // Names that are not reused (commands with search text, file names)
    // still add up, so after a while a fresh DataSource takes over: new runs
    // go to it, and the old one is thrown away once its last run is done.
    property int maxNames: 400
    property QtObject ds: null
    readonly property Component maker: Component {
        P5Support.DataSource {
            id: src
            engine: "executable"
            connectedSources: []
            property var names: ({})    // every source name this one has heard of
            property int nameCount: 0
            property int mine: 0        // runs of this one that the engine still holds
            property bool retired: false
            function heard(name) {
                if (!names[name]) {
                    names[name] = true;
                    ++nameCount;
                }
            }
            onNewData: (source, data) => {
                heard(source);
                disconnectSource(source);
                root.done(source, data);
            }
            onSourceRemoved: source => {
                heard(source);
                if (root.used[source] === src) {
                    delete root.used[source];
                    --mine;
                }
                root.tidy(src);
            }
        }
    }
    function tidy(src) {
        if (src === ds && !src.retired && src.nameCount >= maxNames) {
            src.retired = true;
            ds = maker.createObject(root);
        }
        if (src.retired && src.mine <= 0)
            src.destroy();
    }
    Component.onCompleted: ds = maker.createObject(root)

    // run(cmd): skipped while the same command still runs (slow polls pile up
    // into one). run(cmd, true): a toggle asked for again while it still runs
    // (a quick double mute click) runs once more when the first has finished.
    // start(cmd): always runs at once (launching apps, opening files).
    function run(cmd, repeat, now) {
        if (now || !(busy[cmd] > 0))
            start(cmd);
        else if (repeat)
            again[cmd] = true;
    }
    function start(cmd) {
        if (!ds)
            ds = maker.createObject(root);
        busy[cmd] = (busy[cmd] || 0) + 1;
        const name = nameFor(cmd);
        used[name] = ds;
        ++ds.mine;
        ds.connectSource(name);
    }

    function done(source, data) {
        const cut = source.lastIndexOf(" #tw");
        const cmd = cut >= 0 ? source.substring(0, cut) : source;
        if (busy[cmd] > 1)
            busy[cmd]--;
        else
            delete busy[cmd];
        const code = data["exit code"];
        if (code !== 0) {
            const err = String(data["stderr"] || "").trim().substring(0, 200);
            console.warn("tidewater:", label(cmd), "exited with", code + (err ? ": " + err : ""));
        }
        // start the wanted re-run first, so a handler that runs the same
        // command again is folded into it instead of running it twice
        if (again[cmd] && !(busy[cmd] > 0)) {
            delete again[cmd];
            start(cmd);
        }
        finished(cmd, data["stdout"], code);
    }

    // A short name for a command in the log: the program (or the script run by
    // bash or python3) and its subcommand, without paths or arguments that
    // could hold search text, user names or network names.
    function label(cmd) {
        const m = /^(?:bash|sh|python3)\s+('(?:[^']|'\\'')*'|\S+)\s*(.*)$/.exec(cmd);
        let name, rest;
        if (m) {
            name = m[1].replace(/'/g, "").split("/").pop();
            rest = m[2];
        } else {
            const i = cmd.search(/\s|$/);
            name = cmd.substring(0, i);
            rest = cmd.substring(i);
        }
        const sub = rest.split(/\s+/).filter(w => w.length > 0 && !w.startsWith("-"))[0];
        return sub && /^[A-Za-z][\w.-]*$/.test(sub) ? name + " " + sub : name;
    }

    // Single-quote an argument for the shell.
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
}
