#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 addition-official
#
# Restart Plasma's shell (panels, widgets, desktop) so it loads new code and
# settings. Works however Plasma was started: through systemd or not.
#
#   ./restart-plasma.sh          restart
#   ./restart-plasma.sh stop     stop only (used by tidy-tray.sh and uninstall.sh)
#   ./restart-plasma.sh start    start only

set -u
die() { printf '\033[1;31mxx\033[0m  %s\n' "$*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "Run this as your normal user, not with sudo."

running() { pgrep -u "$(id -u)" -x plasmashell >/dev/null; }
# Plasma holds the D-Bus name org.kde.plasmashell from early in its startup
# until just after it quits. Without busctl it can't be checked, and the
# waits for it below are skipped.
has_busctl=0
command -v busctl >/dev/null 2>&1 && has_busctl=1
bus_free() { ! busctl --user status org.kde.plasmashell >/dev/null 2>&1; }

# After Plasma has quit: stop Tidewater's helpers that can outlive it (the
# taskbar's badge watcher waits up to 25 s for a message), and wait until
# Plasma's old session (its systemd unit) has really ended. A new Plasma
# started while the old one was still winding down crashed on startup.
finish_stop() {
    pkill -u "$(id -u)" -f 'tidewater\.tasks/contents/code/launcher-watch\.sh' 2>/dev/null
    pkill -u "$(id -u)" -f 'com\.canonical\.Unity\.LauncherEntry' 2>/dev/null
    for _ in $(seq 1 40); do
        systemctl --user list-units --state=active --no-legend 'app-plasmashell@*' \
            'plasma-plasmashell.service' 2>/dev/null | grep -q . || break
        sleep 0.25
    done
    return 0
}

stop_plasma() {
    running || { finish_stop; return 0; }
    # still starting (no D-Bus name yet): let it finish first, see start_plasma
    [ "$has_busctl" = 1 ] && for _ in $(seq 1 40); do bus_free || break; sleep 0.25; done
    if systemctl --user is-active --quiet plasma-plasmashell.service 2>/dev/null; then
        systemctl --user stop plasma-plasmashell.service 2>/dev/null
    fi
    running && { kquitapp6 plasmashell >/dev/null 2>&1 || true; }
    for _ in $(seq 1 40); do running || { finish_stop; return 0; }; sleep 0.25; done
    # still there after 10 seconds: ask it to quit the plain way
    pkill -u "$(id -u)" -x plasmashell 2>/dev/null
    for _ in $(seq 1 20); do running || { finish_stop; return 0; }; sleep 0.25; done
    return 1
}

start_plasma() {
    running && return 0
    # The old Plasma can still hold its name for a moment after the process is
    # gone, and a new one started then can crash on startup: wait, then give
    # the session a second to settle.
    [ "$has_busctl" = 1 ] && for _ in $(seq 1 20); do bus_free && break; sleep 0.25; done
    sleep 1
    # kstart is what reliably brings Plasma back, however it was started before.
    if command -v kstart >/dev/null 2>&1; then
        setsid kstart plasmashell >/dev/null 2>&1 &
    elif systemctl --user cat plasma-plasmashell.service >/dev/null 2>&1; then
        systemctl --user start plasma-plasmashell.service 2>/dev/null
    else
        setsid plasmashell >/dev/null 2>&1 &
    fi
    for _ in $(seq 1 40); do running && break; sleep 0.25; done
    running || return 1
    [ "$has_busctl" = 1 ] || { sleep 2; running; return; }
    # Return only once it has started: it has its D-Bus name, then a moment
    # more to load the panels (it takes the name early). Install restarts
    # Plasma twice in a row, and asking a Plasma that is still starting to
    # quit can be ignored ("Plasma didn't stop") or crash it.
    for _ in $(seq 1 60); do
        running || return 1          # it crashed while starting
        if ! bus_free; then
            sleep 1.5
            running
            return
        fi
        sleep 0.25
    done
    running
}

case "${1:-restart}" in
    stop) stop_plasma ;;
    start) start_plasma ;;
    # if Plasma won't stop, starting it again would do nothing: say so
    # (Ctrl+C in between must not leave you without a taskbar)
    *) trap : INT HUP TERM; stop_plasma || die "Plasma didn't stop, so it wasn't restarted."; start_plasma ;;
esac
