#!/bin/sh
# ioniq-starkey.sh - Physical Console Star (0x17) & Steering-Wheel Star (0x02) button mapper for Gen5W_L.
# Listens to system D-Bus com.lge.car.micom.can:
#   - NotifyKeyFrontPannelEvent (0x17 0x01 = press) -> Console / faceplate Star (★)
#   - NotifyKeySWRCEvent        (0x02 0x01 = press) -> Steering-wheel Star (★)
# Modes (independent for panel & wheel):
#   control  -> writes press counter + epoch to /run/ioniqapp/starkey.n (HomeScreen opens IONIQ Control)
#   carplay  -> switches foreground to Apple CarPlay or Android Auto (screen-only OEM transition)
#   precond  -> toggles manual battery pre-conditioning + native Hyundai system pop-up
#   sli      -> sends Speed Limit Info (ISLA mute / SLI) command + native Hyundai pop-up
#   script   -> runs /rw_data/ioniqapp/star.sh or star.sh from USB stick + native Hyundai pop-up
#   off      -> stock Hyundai behavior only
# Usage:
#   ioniq-starkey.sh {control|carplay|precond|sli|script|off|state|wheel_state|watcher_state|watch|restart|simulate [panel|wheel]}
#   ioniq-starkey.sh wheel {control|carplay|precond|sli|script|off}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
BIN="$BASE/bin"
LOGDIR="$BASE/logs"
RUNDIR=${IONIQAPP_RUNDIR:-/run/ioniqapp}
if ! mkdir -p "$LOGDIR" 2>/dev/null || [ ! -w "$LOGDIR" ]; then
    LOGDIR=/tmp
fi
if ! mkdir -p "$RUNDIR" 2>/dev/null || [ ! -w "$RUNDIR" ]; then
    RUNDIR=/tmp
fi

SETTINGS_FILE="$BASE/settings.conf"
[ -f "${0%/*}/ioniq-lang.sh" ] && . "${0%/*}/ioniq-lang.sh"
. "${0%/*}/ioniq-vehicle.sh"

LOG="$LOGDIR/starkey.log"
FLAG="$BASE/starkey_mode"
WFLAG="$BASE/wheelkey_mode"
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

valid_mode() {
    case "$1" in
        control|carplay|precond|sli|script|off) return 0 ;;
        *) return 1 ;;
    esac
}

read_mode_file() {
    [ -f "$1" ] || { echo "off"; return; }
    _m=$(tr -d '\r\n ' < "$1" 2>/dev/null)
    [ "$_m" = "precond" ] && ! has_ev_features && _m="off"
    if valid_mode "$_m" && [ "$_m" != "off" ]; then
        echo "$_m"
    else
        echo "off"
    fi
}

get_mode() {
    read_mode_file "$FLAG"
}

get_wheel_mode() {
    read_mode_file "$WFLAG"
}

any_armed() {
    [ "$(get_mode)" != "off" ] || [ "$(get_wheel_mode)" != "off" ]
}

helper_bin() {
    if [ -x "$BIN/$1" ]; then
        echo "$BIN/$1"
    else
        _sd=${0%/*}
        [ -x "$_sd/$1" ] && echo "$_sd/$1" || echo "$BIN/$1"
    fi
}

bump_control_counter() {
    _cur=$(cat "$CNT" 2>/dev/null || echo "0 0")
    set -- $_cur
    _n=$((${1:-0} + 1))
    _ts=$(date +%s 2>/dev/null || echo 0)
    printf '%s %s\n' "$_n" "$_ts" > "$CNT.tmp" 2>/dev/null && mv -f "$CNT.tmp" "$CNT" 2>/dev/null || true
    chmod 644 "$CNT" 2>/dev/null || true
    chsmack -a '_' "$CNT" 2>/dev/null || true
    log_sk "$1 star pressed (#$_n) -> open IONIQ Control"
}

find_star_script() {
    if [ -f "$BASE/star.sh" ]; then
        echo "$BASE/star.sh"
        return 0
    fi
    for _m in $(awk '$2 ~ "^/media/usb" || $2 ~ "^/run/media" || $2 ~ "^/mnt/usb" {print $2}' /proc/mounts 2>/dev/null); do
        if [ -f "$_m/star.sh" ]; then
            echo "$_m/star.sh"
            return 0
        fi
    done
    if [ "${IONIQAPP_MOCK:-0}" = "1" ] && [ -f /tmp/mock-usb/star.sh ]; then
        echo "/tmp/mock-usb/star.sh"
        return 0
    fi
    return 1
}

run_star_script() {
    _pop=$(helper_bin ioniq-popup.sh)
    _sf=$(find_star_script 2>/dev/null || echo "")
    if [ -z "$_sf" ]; then
        log_sk "$1 star pressed -> star.sh not found"
        if [ -x "$_pop" ]; then
            /bin/sh "$_pop" "$(msg star_script_missing_title)" "$(msg star_script_missing_body)" 6000 </dev/null >/dev/null 2>&1 &
        fi
        return 0
    fi
    _rundir="$BASE/run"
    _slog="$LOGDIR/star-script.log"
    mkdir -p "$_rundir" "$LOGDIR" 2>/dev/null || true
    cp -f "$_sf" "$_rundir/star.sh" 2>/dev/null || return 0
    chmod 755 "$_rundir/star.sh" 2>/dev/null || true
    chsmack -a '_' "$_rundir/star.sh" 2>/dev/null || true
    log_sk "$1 star pressed -> running $_sf"
    (
        {
            echo "[$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 0)] STAR RUN $_sf"
            /bin/sh "$_rundir/star.sh"; rc=$?
            echo "[exit $rc]"
        } > "$_slog" 2>&1
        chsmack -a '_' "$_slog" 2>/dev/null || true
        res=$(grep -a "RESULT:" "$_slog" 2>/dev/null | tail -n 1 | sed 's/.*RESULT: *//')
        [ -n "$res" ] || res=$(grep -a -v '^\[exit ' "$_slog" 2>/dev/null | grep -a '[^[:space:]]' | tail -n 1)
        if [ -x "$_pop" ]; then
            if [ "$rc" = "0" ]; then
                /bin/sh "$_pop" "$(msg usb_done_title star.sh)" "${res:-$(msg usb_done_body)}" 5000
            else
                /bin/sh "$_pop" "$(msg usb_failed_title star.sh) (exit $rc)" "${res:-$(msg usb_failed_body)}" 7000
            fi
        fi
    ) </dev/null >/dev/null 2>&1 &
}

dispatch_action() {
    _which=$1
    _act=$2
    case "$_act" in
        control)
            bump_control_counter "$_which"
            ;;
        carplay)
            _ctl=$(helper_bin ioniqapp-ctl.sh)
            log_sk "$_which star pressed -> switch to CarPlay / Android Auto"
            if [ -x "$_ctl" ] || [ -f "$_ctl" ]; then
                /bin/sh "$_ctl" carplay_front </dev/null >/dev/null 2>&1 &
            fi
            ;;
        precond)
            _pc=$(helper_bin ioniq-precond.sh)
            log_sk "$_which star pressed -> toggle pre-conditioning"
            if [ -x "$_pc" ] || [ -f "$_pc" ]; then
                /bin/sh "$_pc" toggle star </dev/null >/dev/null 2>&1 &
            fi
            ;;
        sli)
            _sli=$(helper_bin ioniq-sli.sh)
            _pop=$(helper_bin ioniq-popup.sh)
            log_sk "$_which star pressed -> trigger SLI / ISLA mute"
            (
                if [ -x "$_sli" ] || [ -f "$_sli" ]; then
                    /bin/sh "$_sli" trigger >/dev/null 2>&1 || true
                fi
                if [ -x "$_pop" ] || [ -f "$_pop" ]; then
                    /bin/sh "$_pop" "$(msg sli_popup_title)" "$(msg sli_sent)" 3500 >/dev/null 2>&1 || true
                fi
                if [ -p /run/iap2bt/vs.notice ]; then
                    ( exec 3<>/run/iap2bt/vs.notice && printf 'speedometer|%s|%s\n' "$(msg sli_popup_title)" "$(msg sli_sent)" >&3 ) 2>/dev/null || true
                fi
            ) </dev/null >/dev/null 2>&1 &
            ;;
        script)
            run_star_script "$_which"
            ;;
    esac
}

handle_press() {
    _src=${1:-panel}
    if [ "$_src" = "wheel" ]; then
        dispatch_action "wheel" "$(get_wheel_mode)"
    else
        dispatch_action "panel" "$(get_mode)"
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

apply_mode_file() {
    _target_file=$1
    _label=$2
    _val=$3
    if ! valid_mode "$_val"; then
        echo "invalid" >&2
        exit 2
    fi
    if [ "$_val" = "off" ]; then
        rm -f "$_target_file" 2>/dev/null || true
    else
        mkdir -p "$BASE" 2>/dev/null || true
        printf '%s\n' "$_val" > "$_target_file"
        chmod 644 "$_target_file" 2>/dev/null || true
        chsmack -a '_' "$_target_file" 2>/dev/null || true
        [ -s "$CNT" ] || { printf '0 0\n' > "$CNT" 2>/dev/null || true; chmod 644 "$CNT" 2>/dev/null || true; chsmack -a '_' "$CNT" 2>/dev/null || true; }
    fi
    sync 2>/dev/null || true
    if any_armed; then
        start_watcher
    else
        stop_watcher
    fi
    log_sk "$_label mode set to: $_val (panel=$(get_mode) wheel=$(get_wheel_mode))"
    echo "$_val"
}

case "${1:-state}" in
    control|carplay|precond|sli|script|off)
        apply_mode_file "$FLAG" "panel" "$1"
        ;;
    wheel)
        apply_mode_file "$WFLAG" "wheel" "${2:-off}"
        ;;
    state)
        get_mode
        ;;
    wheel_state)
        get_wheel_mode
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    simulate)
        handle_press "${2:-panel}"
        echo "simulated"
        ;;
    restart)
        stop_watcher
        any_armed && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        chsmack -a '_' "$PGF" 2>/dev/null || true
        [ -s "$CNT" ] || { printf '0 0\n' > "$CNT" 2>/dev/null || true; chmod 644 "$CNT" 2>/dev/null || true; chsmack -a '_' "$CNT" 2>/dev/null || true; }
        log_sk "==== star-button watcher started (panel=$(get_mode) wheel=$(get_wheel_mode)) ===="
        trap 'rm -f "$PGF"; exit 0' TERM INT
        if ! command -v dbus-monitor >/dev/null 2>&1; then
            log_sk "dbus-monitor unavailable - idling"
            while any_armed; do sleep 10; done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi
        dbus-monitor --system \
            "type='signal',interface='com.lge.car.micom.can',member='NotifyKeyFrontPannelEvent'" \
            "type='signal',interface='com.lge.car.micom.can',member='NotifyKeySWRCEvent'" 2>>"$LOG" |
        {
            _ev="panel"
            while read -r a b c; do
                case "$a $b $c" in
                    *member=NotifyKeyFrontPannelEvent*) _ev="panel"; continue ;;
                    *member=NotifyKeySWRCEvent*)        _ev="wheel"; continue ;;
                esac
                if [ "$_ev" = "panel" ] && [ "$a" = "17" ] && [ "$b" = "01" ]; then
                    handle_press panel
                elif [ "$_ev" = "wheel" ] && [ "$a" = "02" ] && [ "$b" = "01" ]; then
                    handle_press wheel
                fi
            done
        }
        rm -f "$PGF" 2>/dev/null || true
        log_sk "watcher ended (dbus-monitor exited)"
        ;;
    *)
        echo "Usage: $0 {control|carplay|precond|sli|script|off|wheel <mode>|state|wheel_state|watcher_state|watch|restart|simulate [panel|wheel]}" >&2
        exit 2
        ;;
esac
