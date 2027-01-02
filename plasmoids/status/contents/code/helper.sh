#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 addition-official
#
# Tidewater helper. The widget never touches the system itself: every read
# and every switch goes through this one script, so you can read exactly what
# it does, and debug it from a terminal:
#
#   bash helper.sh status          # prints the JSON the widget draws from
#   bash helper.sh wifi off        # any command below works by hand too
#
# Commands: status | wifi on|off | bluetooth on|off | dnd on|off | mic |
#   nightlight | brightness 0-100 | plasma-osd on|off | power |
#   open systemsettings [kcm_name] |
#   volume 0-100 | mute | lock   (the last three are for use by hand: the
#   widget sets the volume through Plasma's own volume module)
#
# Nothing here uses sudo or the network, or writes anywhere but your own config
# (plasma-osd writes plasmaparc and tidewaterrc in ~/.config).

set -u
have() { command -v "$1" >/dev/null 2>&1; }

# JSON string, escaped.
js() {
    local s=${1//\\/\\\\}
    s=${s//\"/\\\"}
    s=${s//$'\t'/ }
    s=${s//$'\n'/ }
    s=${s//[[:cntrl:]]/}          # any other control char would break JSON.parse
    printf '"%s"' "$s"
}
# Whole non-negative number? (Checked before any $(( )): bash evaluates
# array subscripts in arithmetic, so untrusted text there can run commands.)
isnum() { [[ ${1-} =~ ^[0-9]+$ ]]; }
jb() { [ "$1" = 1 ] && printf true || printf false; }
# The on/off argument of a switch; anything else (or nothing) is a usage error.
onoff() {
    case ${1-} in
        on|off) printf '%s' "$1" ;;
        *) echo "usage: helper.sh $cmd on|off" >&2; exit 2 ;;
    esac
}

# busctl waits 25 seconds for a program that doesn't answer; 2 is plenty.
prop() { timeout 2 busctl --user get-property "$@" 2>/dev/null; }
isbool() { [[ ${1-} == true || ${1-} == false ]]; }

PD=org.kde.Solid.PowerManagement
SB=/org/kde/ScreenBrightness

first_display() {
    prop "$PD" "$SB" org.kde.ScreenBrightness DisplaysDBusNames \
        | grep -o '"[A-Za-z0-9_]*"' | head -1 | tr -d '"'
}

# ---- status ------------------------------------------------------------------
# Each part below prints one line of JSON with what it found, and nothing when
# what it asked did not answer: the widget then keeps what it last knew. The
# parts run side by side, and every program in them has its own time limit, so
# one that hangs (right after sleep, say) holds up neither the others nor them.

st_network() {
    local wifi_hw=0 wifi_on=0 wifi_blocked=0 ssid="" eth_hw=0 eth_on=0 eth_speed="" signal=0 radio list
    if have nmcli; then
        radio=$(timeout 1.5 nmcli -t -f WIFI radio 2>/dev/null); [ $? = 124 ] && return
        list=$(timeout 1.5 nmcli -t -f TYPE,STATE,DEVICE,CONNECTION device 2>/dev/null); [ $? = 124 ] && return
        [ "$radio" = enabled ] && wifi_on=1
        while IFS=: read -r type state dev conn; do
            # nmcli -t escapes ":" as "\:" and "\" as "\\"
            conn=${conn//\\\\/$'\001'}
            conn=${conn//\\:/:}
            conn=${conn//$'\001'/\\}
            case $type in
                wifi)
                    wifi_hw=1
                    [[ $state == connected* ]] && ssid=$conn ;;
                ethernet)
                    eth_hw=1
                    if [[ $state == connected* ]] && [ "$eth_on" = 0 ]; then
                        eth_on=1
                        local sp
                        sp=$(cat "/sys/class/net/$dev/speed" 2>/dev/null || echo -1)
                        if [ "${sp:-0}" -ge 1000 ] 2>/dev/null; then
                            eth_speed=$(awk -v s="$sp" 'BEGIN{printf "%g Gbit/s", s/1000}')
                        elif [ "${sp:-0}" -gt 0 ] 2>/dev/null; then
                            eth_speed="$sp Mbit/s"
                        fi
                    fi ;;
            esac
        done <<<"$list"
        if [ -n "$ssid" ]; then
            list=$(timeout 1.5 nmcli -t -f IN-USE,SIGNAL device wifi list --rescan no 2>/dev/null); [ $? = 124 ] && return
            signal=$(awk -F: '$1=="*"{print $2; exit}' <<<"$list")
        fi
    fi
    # The kernel knows about Wi-Fi hardware even while it's switched off, when
    # some drivers drop out of NetworkManager's device list. Look there too.
    for phy in /sys/class/ieee80211/*; do [ -e "$phy" ] && wifi_hw=1 && break; done
    local rf soft=0 hard=0
    for rf in /sys/class/rfkill/rfkill*; do
        [ "$(cat "$rf/type" 2>/dev/null)" = wlan ] || continue
        wifi_hw=1
        [ "$(cat "$rf/soft" 2>/dev/null)" = 1 ] && soft=1
        [ "$(cat "$rf/hard" 2>/dev/null)" = 1 ] && hard=1
    done
    [ "$soft" = 1 ] && wifi_on=0
    [ "$hard" = 1 ] && { wifi_on=0; wifi_blocked=1; }
    printf '{"wifiHw":%s,"wifiOn":%s,"ssid":%s,"signal":%s,"wifiBlocked":%s,"ethHw":%s,"ethOn":%s,"ethSpeed":%s}\n' \
        "$(jb $wifi_hw)" "$(jb $wifi_on)" "$(js "$ssid")" "${signal:-0}" "$(jb $wifi_blocked)" \
        "$(jb $eth_hw)" "$(jb $eth_on)" "$(js "$eth_speed")"
}

st_bluetooth() {
    # Bluetooth (BlueZ)
    local bt_hw=0 bt_on=0 bt_n=0 bt_ok=0 show
    if have bluetoothctl; then
        show=$(timeout 2 bluetoothctl show 2>/dev/null)
        if grep -q '^Controller' <<<"$show"; then
            bt_hw=1
            bt_ok=1
            grep -q 'Powered: yes' <<<"$show" && bt_on=1
            bt_n=$(timeout 2 bluetoothctl devices Connected 2>/dev/null | grep -c '^Device')
        fi
    fi

    # The kernel lists Bluetooth adapters even when they're switched off or
    # bluetoothd isn't answering.
    local hci rf
    for hci in /sys/class/bluetooth/hci*; do [ -e "$hci" ] && bt_hw=1 && break; done
    for rf in /sys/class/rfkill/rfkill*; do
        [ "$(cat "$rf/type" 2>/dev/null)" = bluetooth ] && bt_hw=1
    done
    printf '{"btHw":%s,"btOn":%s,"btConnected":%s,"btOk":%s}\n' "$(jb $bt_hw)" "$(jb $bt_on)" "${bt_n:-0}" "$(jb $bt_ok)"
}

st_mic() {
    local mic_hw=0 mic_on=0 mic_name="" v
    if have wpctl; then
        v=$(timeout 2 wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null); [ $? = 124 ] && return
        if [ -n "$v" ]; then
            mic_hw=1
            [[ $v == *MUTED* ]] || mic_on=1
            mic_name=$(timeout 2 wpctl inspect @DEFAULT_AUDIO_SOURCE@ 2>/dev/null \
                | sed -n 's/.*node\.description = "\(.*\)"/\1/p' | head -1)
        fi
    fi
    printf '{"micHw":%s,"micOn":%s,"micName":%s}\n' "$(jb $mic_hw)" "$(jb $mic_on)" "$(js "$mic_name")"
}

# Brightness (powerdevil), laptop panels and DDC monitors alike
st_brightness() {
    local bri=-1 d t cur max v
    v=$(prop "$PD" "$SB" org.kde.ScreenBrightness DisplaysDBusNames); [ $? = 124 ] && return
    d=$(grep -o '"[A-Za-z0-9_]*"' <<<"$v" | head -1 | tr -d '"')
    if [ -n "$d" ]; then
        v=$(prop "$PD" "$SB/$d" org.kde.ScreenBrightness.Display Brightness MaxBrightness) || return
        { read -r t cur; read -r t max; } <<<"$v"
        isnum "$cur" && isnum "$max" && [ "$max" -gt 0 ] && bri=$(( (cur * 100 + max / 2) / max ))
    fi
    printf '{"bri":%s}\n' "$bri"
}

st_nightlight() {
    local v t hw on inh run
    v=$(prop org.kde.KWin /org/kde/KWin/NightLight org.kde.KWin.NightLight available enabled inhibited running) || return
    { read -r t hw; read -r t on; read -r t inh; read -r t run; } <<<"$v"
    isbool "$hw" && isbool "$on" && isbool "$inh" && isbool "$run" || return
    printf '{"nlHw":%s,"nlOn":%s,"nlInhibited":%s,"nlRunning":%s}\n' "$hw" "$on" "$inh" "$run"
}

st_dnd() {
    # Do not disturb (the same key Plasma's own notification applet writes)
    local dnd=0 until
    until=$(timeout 2 kreadconfig6 --file plasmanotifyrc --group DoNotDisturb --key Until 2>/dev/null); [ $? = 124 ] && return
    if [ -n "$until" ]; then
        local y mo dd h mi s
        IFS=, read -r y mo dd h mi s <<<"$until"
        if [ -n "$y" ] && [ "$(date -d "$y-$mo-$dd ${h:-0}:${mi:-0}:${s:-0}" +%s 2>/dev/null || echo 0)" -gt "$(date +%s)" ]; then
            dnd=1
        fi
    fi
    printf '{"dnd":%s}\n' "$(jb $dnd)"
}

status() {
    local part
    # waits for all of them; each ends by itself within about 4 seconds
    for part in network bluetooth mic brightness nightlight dnd; do "st_$part" & done
    wait
}

cmd=${1:-status}
shift || true
case $cmd in
    status) status ;;
    wifi)                                                 # on | off
        want=$(onoff "${1-}") || exit 2
        if [ "$want" = on ]; then
            # clear a soft block too (Plasma's airplane mode / Wi-Fi switch sets one)
            rfkill unblock wlan 2>/dev/null || true
            nmcli radio wifi on
        else
            nmcli radio wifi off
        fi ;;
    bluetooth)                                            # on | off
        want=$(onoff "${1-}") || exit 2
        if [ "$want" = on ]; then
            rfkill unblock bluetooth 2>/dev/null
            timeout 4 bluetoothctl power on
        else
            timeout 4 bluetoothctl power off
        fi ;;
    plasma-osd)                                           # on | off
        # Plasma's own volume popup (System Settings > Sound > Configure
        # volume controls). "off" while Tidewater's popup is on, so only one
        # shows; "on" puts back what you had before Tidewater switched it off.
        # What you had is kept in tidewaterrc until it is put back.
        want=$(onoff "${1-}") || exit 2
        have kwriteconfig6 && have kreadconfig6 || exit 0
        tw() { kwriteconfig6 --file tidewaterrc --group PlasmaVolumePopup "$@"; }
        pa() { kwriteconfig6 --file plasmaparc --group General --notify "$@"; }
        saved=$(kreadconfig6 --file tidewaterrc --group PlasmaVolumePopup --key Saved)
        if [ "$want" = off ]; then
            if [ "$saved" != true ]; then
                tw --key VolumeOsd "$(kreadconfig6 --file plasmaparc --group General --key VolumeOsd --default true)"
                tw --key MuteOsd "$(kreadconfig6 --file plasmaparc --group General --key MuteOsd --default true)"
                tw --key Saved true
            fi
            pa --key VolumeOsd --type bool false
            pa --key MuteOsd --type bool false
        elif [ "$saved" = true ]; then
            for k in VolumeOsd MuteOsd; do
                v=$(kreadconfig6 --file tidewaterrc --group PlasmaVolumePopup --key "$k" --default true)
                [ "$v" = false ] || v=true
                pa --key "$k" --type bool "$v"
            done
            tw --key VolumeOsd --delete
            tw --key MuteOsd --delete
            tw --key Saved --delete
        fi ;;
    mic) wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle ;;
    mute) wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle ;;
    volume)                                               # 0-100
        isnum "${1-}" || exit 2
        wpctl set-volume @DEFAULT_AUDIO_SINK@ "$1%"
        wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 ;;
    brightness)                                           # 0-100
        d=$(first_display)
        [ -n "$d" ] || exit 1
        max=$(prop "$PD" "$SB/$d" org.kde.ScreenBrightness.Display MaxBrightness | awk '{print $2}')
        isnum "${1-}" && isnum "$max" || exit 2
        # flag 1 = don't flash Plasma's OSD while dragging our own slider
        busctl --user call "$PD" "$SB/$d" org.kde.ScreenBrightness.Display \
            SetBrightness iu $(( $1 * max / 100 )) 1 ;;
    nightlight-on)
        # never set up: all day, as on Windows; else the schedule you chose
        [ -n "$(kreadconfig6 --file kwinrc --group NightColor --key Mode)" ] \
            || kwriteconfig6 --file kwinrc --group NightColor --key Mode --notify Constant
        kwriteconfig6 --file kwinrc --group NightColor --key Active --type bool --notify true ;;
    nightlight)
        busctl --user call org.kde.kglobalaccel /component/kwin \
            org.kde.kglobalaccel.Component invokeShortcut s "Toggle Night Color" ;;
    dnd)                                                  # on | off
        want=$(onoff "${1-}") || exit 2
        if [ "$want" = on ]; then
            kwriteconfig6 --file plasmanotifyrc --group DoNotDisturb --key Until --notify "2099,12,31,23,59,59"
        else
            kwriteconfig6 --file plasmanotifyrc --group DoNotDisturb --key Until --notify --delete
        fi ;;
    open)                                  # open systemsettings [kcm_name]
        # Only System Settings, optionally on one of its pages: never any
        # other program, whatever the caller passes.
        [ "${1-}" = systemsettings ] || { echo "usage: helper.sh open systemsettings [kcm_name]" >&2; exit 2; }
        if [ $# -eq 1 ]; then
            setsid -f systemsettings >/dev/null 2>&1
        elif [ $# -eq 2 ] && [[ $2 =~ ^kcm_[a-z0-9_]+$ ]]; then
            setsid -f systemsettings "$2" >/dev/null 2>&1
        else
            echo "usage: helper.sh open systemsettings [kcm_name]" >&2; exit 2
        fi ;;
    power) busctl --user call org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt promptAll ;;
    lock) loginctl lock-session ;;
    *) echo "unknown command: $cmd" >&2; exit 2 ;;
esac
