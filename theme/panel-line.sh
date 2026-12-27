#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 addition-official
#
# The blue lines along the top of the panel (over a widget whose popup is open,
# over whatever has the keyboard, over the system tray): Windows has none.
# Several parts of Plasma draw one, each with the same picture from the Plasma
# theme, widgets/tabbar. This puts a copy of that picture with those lines made
# transparent in your home folder, where Plasma looks first, so none of them
# show, whichever part draws them.
#
#   panel-line.sh install    (used by install.sh)
#   panel-line.sh remove     (used by uninstall.sh)
#
# Plasma only sees the change after a restart (restart-plasma.sh).
set -euo pipefail
HERE=$(dirname "$(readlink -f "$0")")
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }

# "default" is Breeze, which Plasma also uses for every picture another theme
# doesn't have, so this covers Breeze Light, Breeze Dark and most others.
SUB=plasma/desktoptheme/default
DIR="${XDG_DATA_HOME:-$HOME/.local/share}/$SUB"
# .svgz: Plasma looks for that before .svg, also in the system's folder
PIC="$DIR/widgets/tabbar.svgz"
META="$DIR/metadata.json"
MARK="$DIR/.tidewater"        # there when the picture is ours

case "${1:-}" in
install)
    if [ ! -e "$MARK" ] && { [ -e "$PIC" ] || [ -e "$DIR/widgets/tabbar.svg" ]; }; then
        warn "You have your own $DIR/widgets/tabbar, so it is left alone (Plasma's blue panel lines stay)."
        exit 0
    fi
    # Plasma reads a theme's description from the first folder it finds, which
    # is now this one: without it here, the whole theme would stop loading. A
    # link, so it is always the system's current one.
    if [ ! -e "$META" ]; then
        sys=""
        IFS=: read -ra dirs <<<"${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
        for d in "${dirs[@]}" /usr/share; do
            if [ -f "$d/$SUB/metadata.json" ]; then sys="$d/$SUB/metadata.json"; break; fi
        done
        if [ -z "$sys" ]; then
            warn "Plasma's default theme was not found, so its blue panel lines stay."
            exit 0
        fi
        mkdir -p "$DIR"
        ln -sfn "$sys" "$META"
    fi
    mkdir -p "$DIR/widgets"
    touch "$MARK"
    gzip -nc "$HERE/tabbar.svg" > "$PIC.new"
    mv -f "$PIC.new" "$PIC"
    ;;
remove)
    [ -e "$MARK" ] || exit 0
    rm -f "$PIC" "$PIC.new" "$MARK"
    # our link to the system's description, and the folders if nothing else is
    # in them: anything you put there yourself stays (and still needs the link)
    rmdir "$DIR/widgets" 2>/dev/null || true
    if [ -L "$META" ] && [ "$(ls -A "$DIR")" = metadata.json ]; then
        rm -f "$META"
        rmdir "$DIR" 2>/dev/null || true
    fi
    ;;
*) echo "usage: $0 install|remove" >&2; exit 2 ;;
esac
