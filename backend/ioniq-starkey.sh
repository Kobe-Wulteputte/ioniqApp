#!/bin/sh
# ioniq-starkey.sh - Physical Star (Custom) button remap for Gen5W_L.
# Listens to system D-Bus com.lge.car.micom.can NotifyKeyFrontPannelEvent (0x17 0x01 = press).
# Modes:
#   control  -> writes press counter + epoch to /run/ioniqapp/starkey.n (HomeScreen opens IONIQ Control)
#   precond  -> toggles manual battery pre-conditioning + native Hyundai system pop-up
#   off      -> stock behavior only
# Usage: ioniq-starkey.sh {control|precond|off|state|watch|restart|simulate}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
BIN="$BASE/bin"
LOGDIR="$BASE/logs"
RUNDIR=/run/ioniqapp
mkdir -p "$LOGDIR" "$RUNDIR" 2>/dev/null || { LOGDIR=/tmp; RUNDIR=/tmp; }

LOG="$LOGDIR/starkey.log"
FLAG="$BASE/starkey_mode"
PGF="$RUNDIR/starkey.pgid"
CNT="$RUNDIR/starkey.n"

log_sk() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG" 2>/dev/null || true
    chsmack -a '_' "$LOG" 2>/dev/null || true
}

is_running() {
    [ -f "$PGF" ] || return 1
    _p=$(cat "$PGF" 2>/dev/null || echo "")
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && grep -q 'ioniq-starkey' "/proc/$_p/cmdline" 2>/dev/null
}

get_mode() {
    [ -f "$FLAG" ] || { echo "off"; return; }
    _m=$(cat "$FLAG" 2>/dev/null | tr -d '\r\n')
    case "$_m" in
        control|precond) echo "$_m" ;;
        *) echo "off" ;;
    esac
}

bump_control_counter() {
    _cur=$(cat "$CNT" 2>/dev/null || echo "0 0")
    set -- $_cur
    _n=$((${1:-0} + 1))
    _ts=$(date +%s 2>/dev/null || echo 0)
    printf '%s %s\n' "$_n" "$_ts" > "$CNT.tmp" 2>/dev/null && mv -f "$CNT.tmp" "$CNT" 2>/dev/null || true
    chmod 644 "$CNT" 2>/dev/null || true
    chsmack -a '_' "$CNT" 2>/dev/null || true
    log_sk "star pressed (#$_n) -> open IONIQ Control"
}

handle_press() {
    _m=$(get_mode)
    if [ "$_m" = "precond" ]; then
        log_sk "star pressed -> toggle pre-conditioning"
        if [ -x "$BIN/ioniq-precond.sh" ]; then
            /bin/sh "$BIN/ioniq-precond.sh" toggle star </dev/null >/dev/null 2>&1 &
        fi
    elif [ "$_m" = "control" ]; then
        bump_control_counter
    fi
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
    control|precond)
        printf '%s\n' "$1" > "$FLAG"
        chmod 644 "$FLAG" 2>/dev/null || true
        chsmack -a '_' "$FLAG" 2>/dev/null || true
        [ -s "$CNT" ] || { printf '0 0\n' > "$CNT" 2>/dev/null || true; chmod 644 "$CNT" 2>/dev/null || true; chsmack -a '_' "$CNT" 2>/dev/null || true; }
        sync 2>/dev/null || true
        start_watcher
        log_sk "mode set to: $1"
        echo "$1"
        ;;
    off)
        rm -f "$FLAG" 2>/dev/null || true
        stop_watcher
        sync 2>/dev/null || true
        log_sk "mode set to: off (watcher stopped)"
        echo "off"
        ;;
    state)
        get_mode
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    simulate)
        handle_press
        echo "simulated"
        ;;
    restart)
        stop_watcher
        [ "$(get_mode)" != "off" ] && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        chsmack -a '_' "$PGF" 2>/dev/null || true
        [ -s "$CNT" ] || { printf '0 0\n' > "$CNT" 2>/dev/null || true; chmod 644 "$CNT" 2>/dev/null || true; chsmack -a '_' "$CNT" 2>/dev/null || true; }
        log_sk "==== star-button watcher started (mode=$(get_mode)) ===="
        trap 'rm -f "$PGF"; exit 0' TERM INT
        if ! command -v dbus-monitor >/dev/null 2>&1; then
            log_sk "dbus-monitor unavailable - idling"
            while [ "$(get_mode)" != "off" ]; do sleep 10; done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi
        dbus-monitor --system "type='signal',interface='com.lge.car.micom.can',member='NotifyKeyFrontPannelEvent'" 2>>"$LOG" |
        while read -r a b c; do
            [ "$a" = "17" ] && [ "$b" = "01" ] || continue
            handle_press
        done
        rm -f "$PGF" 2>/dev/null || true
        log_sk "watcher ended (dbus-monitor exited)"
        ;;
    *)
        echo "Usage: $0 {control|precond|off|state|watcher_state|watch|restart|simulate}" >&2
        exit 2
        ;;
esac
