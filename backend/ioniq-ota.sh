#!/bin/sh
# ioniq-ota.sh - Block Hyundai OTA updates (AppDMClient offline mode) without affecting Bluelink/SOS.
# Calls com.lge.hkmc.avn.upgrade.fota /fotaInterface setOFFlineMode(1) and keeps /update/offline_status=1.
# Usage: ioniq-ota.sh {on|off|state|client_state|last_check|watch|restart}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
LOGDIR="$BASE/logs"
RUNDIR=/run/ioniqapp
mkdir -p "$LOGDIR" "$RUNDIR" 2>/dev/null || { LOGDIR=/tmp; RUNDIR=/tmp; }

LOG="$LOGDIR/ota-block.log"
FLAG="$BASE/ota_block"
PGF="$RUNDIR/ota.pgid"
STF="/update/offline_status"
DML="/log_data/AppUpgrade/fota/DMClient.log"
FOTA="com.lge.hkmc.avn.upgrade.fota"
PROV="com.lge.hkmc.tms.provisionapp"

if [ -f /tmp/session_appmgr.env ]; then
    . /tmp/session_appmgr.env 2>/dev/null || true
fi
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -f /tmp/session_appmgr ]; then
    DBUS_SESSION_BUS_ADDRESS=$(cat /tmp/session_appmgr 2>/dev/null || echo "")
fi
export DBUS_SESSION_BUS_ADDRESS

log_o() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 0)" "$*" >> "$LOG" 2>/dev/null || true
    chsmack -a '_' "$LOG" 2>/dev/null || true
}

is_running() {
    [ -f "$PGF" ] || return 1
    _p=$(cat "$PGF" 2>/dev/null || echo "")
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && grep -q 'ioniq-ota' "/proc/$_p/cmdline" 2>/dev/null
}

cur_state() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        [ -f "$FLAG" ] && echo "1" || echo "0"
        return
    fi
    head -c 8 "$STF" 2>/dev/null | tr -cd '01' | cut -c1
}

set_mode() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        echo "0"
        return 0
    fi
    if ! command -v dbus-send >/dev/null 2>&1 || [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        echo "no session bus"
        return 1
    fi
    r=$(dbus-send --session --print-reply --reply-timeout=10000 --dest="$FOTA" /fotaInterface \
        "$FOTA.fotaInterface.setOFFlineMode" "int32:$1" 2>&1) || {
        printf '%s\n' "$r" | tail -n 1 | cut -c1-120
        return 1
    }
    printf '%s\n' "$r" | sed -n 's/.*int32 *//p' | sed -n '1p'
    return 0
}

car_privacy_mode() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ] || ! command -v dbus-send >/dev/null 2>&1 || [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        echo "false"
        return
    fi
    dbus-send --session --print-reply --reply-timeout=5000 --dest="$PROV" /provInterface \
        "$PROV.provInterface.GetPrivacyMode" 2>/dev/null | sed -n 's/.*boolean *//p' | sed -n '1p'
}

last_check() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        echo "2026-12-20 08:15:00"
        return
    fi
    _t=$(grep -a 'Start Device Init' "$DML" 2>/dev/null | tail -n 1 | \
        sed -n 's/^\[\([0-9][0-9]\)-\([0-9][0-9]\)-\([0-9][0-9]\) \([0-9:]*\):[0-9]*\].*/20\3-\2-\1 \4/p')
    echo "${_t:-none}"
}

MSG=""
apply_block() {
    c=$(cur_state)
    [ "$c" = "1" ] && return 0
    r=$(set_mode 1) || { MSG="AppDMClient unavailable ($r)"; return 1; }
    sync 2>/dev/null || true
    n=$(cur_state)
    if [ "$n" != "1" ]; then
        MSG="AppDMClient replied $r but remains online (state '${n:-none}')"
        return 2
    fi
    MSG="AppDMClient was online ('${c:-none}') -> set offline (reply $r)"
    return 0
}

start_watcher() {
    is_running && return 0
    if command -v setsid >/dev/null 2>&1; then
        setsid /bin/sh "$0" watch </dev/null >/dev/null 2>&1 &
    else
        nohup /bin/sh "$0" watch </dev/null >/dev/null 2>&1 &
    fi
}

stop_watcher() {
    if [ -f "$PGF" ]; then
        _p=$(cat "$PGF" 2>/dev/null || echo "")
        [ -n "$_p" ] && is_running && { kill -TERM "-$_p" 2>/dev/null || kill "$_p" 2>/dev/null || true; }
        rm -f "$PGF" 2>/dev/null || true
    fi
}

case "${1:-state}" in
    on)
        printf '1\n' > "$FLAG"
        chmod 644 "$FLAG" 2>/dev/null || true
        chsmack -a '_' "$FLAG" 2>/dev/null || true
        sync 2>/dev/null || true
        MSG="AppDMClient already offline"
        if apply_block; then
            log_o "ON: $MSG (last check: $(last_check))"
            echo "blocked"
        else
            log_o "ON: $MSG - watcher retrying every 10s"
            echo "armed"
        fi
        start_watcher
        ;;
    off)
        rm -f "$FLAG" 2>/dev/null || true
        stop_watcher
        sync 2>/dev/null || true
        m=$(car_privacy_mode)
        if [ "$m" = "true" ]; then
            log_o "OFF: watcher stopped (car Offline mode is ON so client stays offline)"
        elif [ "$(cur_state)" = "1" ]; then
            if r=$(set_mode 0); then
                log_o "OFF: watcher stopped; AppDMClient restored online (reply $r)"
            else
                log_o "OFF: watcher stopped; AppDMClient did not reply ($r) - resets on next boot"
            fi
        else
            log_o "OFF: watcher stopped; AppDMClient already online"
        fi
        echo "off"
        ;;
    state)
        if [ -f "$FLAG" ]; then echo "on"; else echo "off"; fi
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    client_state)
        c=$(cur_state)
        if [ "$c" = "1" ]; then echo "offline"
        elif [ "$c" = "0" ]; then echo "online"
        else echo "unknown"
        fi
        ;;
    last_check)
        last_check
        ;;
    restart)
        stop_watcher
        [ -f "$FLAG" ] && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        chsmack -a '_' "$PGF" 2>/dev/null || true
        log_o "==== OTA guard watcher started (client='$(cur_state)', last='$(last_check)') ===="
        bad=0
        hold=0
        i=0
        trap 'rm -f "$PGF"; exit 0' TERM INT
        while [ -f "$FLAG" ]; do
            i=$((i + 1))
            [ $((i % 360)) -eq 0 ] && log_o "heartbeat: client='$(cur_state)', last='$(last_check)'"
            if [ "$hold" -gt 0 ]; then
                hold=$((hold - 1))
            elif apply_block; then
                [ "$bad" -gt 0 ] && log_o "AppDMClient answers again -> offline"
                case "$MSG" in *"-> set offline"*) log_o "$MSG" ;; esac
                bad=0
            else
                rc=$?
                bad=$((bad + 1))
                [ "$bad" -eq 1 ] && log_o "$MSG - retrying"
                [ "$rc" -eq 2 ] && hold=5
            fi
            MSG=""
            sleep 10
        done
        rm -f "$PGF" 2>/dev/null || true
        log_o "watcher ended (OTA guard disabled)"
        ;;
    *)
        echo "Usage: $0 {on|off|state|watcher_state|client_state|last_check|watch|restart}" >&2
        exit 2
        ;;
esac
