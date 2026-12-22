#!/bin/sh
# ioniq-sli.sh - Event-driven EU UNECE Speed Limit Information (SLI) on Ignition for Gen5W_L.
#
# Replaces continuous 15-second CAN polling loops with a zero-CPU D-Bus ignition signal watcher:
#   - Fires ONCE per ignition cycle (cold boot with IGN ON, plus every warm 0 -> 1 ign_status
#     transition emitted by ApplicationManager on /tmp/session_appmgr — even after a short stop
#     where the head unit stays warm in standby).
#   - Never writes to '/' (stages busctl once in tmpfs /run/ioniqapp/AppHomeScreen when needed)
#     and never overrides manual mid-drive speed-limit mode changes.
#
# Modes (persisted in /rw_data/ioniqapp/sli_mode):
#   off     -> disabled (100% stock EU UNECE behavior; watcher stopped)
#   oem     -> sends OEM session D-Bus vrSetISLA(int32:0) to AppSetup (switches usmSpeedLimit -> 2
#              via vehicle's configured USM CAN frame 0x0013 / 0x00C2)
#   can4ae  -> sends vrSetISLA(int32:0) + single-shot 120 ms M-CAN 0x04AE SLI pulse via
#              micommanager SetCANMicomRecv (verified on 2024-2025 Kia/Hyundai UNECE e.g. Sportage HEV)
#
# Usage: ioniq-sli.sh {off|oem|can4ae|state|watcher_state|last_event|trigger|watch|restart}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
LOGDIR="$BASE/logs"
RUNDIR=/run/ioniqapp
mkdir -p "$LOGDIR" "$RUNDIR" 2>/dev/null || { LOGDIR=/tmp; RUNDIR=/tmp; }

LOG="$LOGDIR/sli.log"
FLAG="$BASE/sli_mode"
PGF="$RUNDIR/sli.pgid"
LASTF="$RUNDIR/sli.last"
BUSCTL_STAGE="$RUNDIR/AppHomeScreen"

log_sli() {
    if [ -f "$LOG" ]; then
        _sz=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ' || echo 0)
        case "$_sz" in
            ''|*[!0-9]*) ;;
            *) [ "$_sz" -gt 131072 ] && tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null || true ;;
        esac
    fi
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$LOG" 2>/dev/null || true
}

set_last() {
    _stamp="$(date '+%H:%M:%S' 2>/dev/null || echo now) ($1)"
    printf '%s\n' "$_stamp" > "$LASTF.tmp" 2>/dev/null && mv -f "$LASTF.tmp" "$LASTF" 2>/dev/null || true
    chmod 644 "$LASTF" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$LASTF" 2>/dev/null || true
}

is_running() {
    [ -f "$PGF" ] || return 1
    _p=$(cat "$PGF" 2>/dev/null || echo "")
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && grep -q 'ioniq-sli' "/proc/$_p/cmdline" 2>/dev/null
}

get_mode() {
    [ -f "$FLAG" ] || { echo "off"; return; }
    _m=$(tr -d '\r\n ' < "$FLAG" 2>/dev/null)
    case "$_m" in
        oem|can4ae) echo "$_m" ;;
        *) echo "off" ;;
    esac
}

load_session_bus() {
    DBUS_SESSION_BUS_ADDRESS=""
    if [ -f /tmp/session_appmgr.env ]; then
        . /tmp/session_appmgr.env 2>/dev/null || true
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -f /tmp/session_appmgr ]; then
        DBUS_SESSION_BUS_ADDRESS=$(head -n 1 /tmp/session_appmgr 2>/dev/null | tr -d '\r\n')
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        for _sp in $(pidof ApplicationManager AppSetup AppHomeScreen 2>/dev/null || true); do
            [ -r "/proc/$_sp/environ" ] || continue
            DBUS_SESSION_BUS_ADDRESS=$(tr '\0' '\n' < "/proc/$_sp/environ" 2>/dev/null | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' | head -n 1)
            [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && break
        done
    fi
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || return 1
    export DBUS_SESSION_BUS_ADDRESS
    return 0
}

query_ign_status() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        echo 1
        return 0
    fi
    load_session_bus || { echo -1; return 1; }
    command -v dbus-send >/dev/null 2>&1 || { echo -1; return 1; }
    _out=$(dbus-send --session --print-reply --reply-timeout=2000 \
        --dest=com.lge.hyundai.avn.appmanager /Information \
        com.lge.avn.appmanager.info.ask_ign_status 2>/dev/null | awk '/int32/{print $2; exit}')
    case "$_out" in
        0|1) echo "$_out"; return 0 ;;
        *)   echo -1; return 1 ;;
    esac
}

ensure_busctl_stage() {
    [ -x "$BUSCTL_STAGE" ] && return 0
    [ -x /usr/bin/busctl ] || return 1
    mkdir -p "$RUNDIR" 2>/dev/null || return 1
    cp -f /usr/bin/busctl "$BUSCTL_STAGE.tmp" 2>/dev/null || return 1
    chmod 755 "$BUSCTL_STAGE.tmp" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$RUNDIR" "$BUSCTL_STAGE.tmp" 2>/dev/null || true
    mv -f "$BUSCTL_STAGE.tmp" "$BUSCTL_STAGE" 2>/dev/null || return 1
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$BUSCTL_STAGE" 2>/dev/null || true
    return 0
}

pause_120ms() {
    if command -v usleep >/dev/null 2>&1; then
        usleep 120000 2>/dev/null && return 0
    fi
    sleep 0.12 2>/dev/null || sleep 1
}

apply_sli() {
    _reason=${1:-manual}
    _mode=${2:-$(get_mode)}
    [ "$_mode" = "off" ] && _mode="can4ae"

    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        log_sli "MOCK apply SLI mode=$_mode reason=$_reason -> ok"
        set_last "$_reason"
        echo "ok:$_mode"
        return 0
    fi

    _oem_rc=1
    if load_session_bus && command -v dbus-send >/dev/null 2>&1; then
        # AppSetup::AppSetting_ModelUsm listens for vrSetISLA(int32:0) -> Speed Limit Information (idempotent)
        if dbus-send --session --type=signal /Information com.lge.avn.appmanager.info.vrSetISLA int32:0 >/dev/null 2>&1; then
            _oem_rc=0
        fi
    fi

    _can_rc="-"
    if [ "$_mode" = "can4ae" ]; then
        if ensure_busctl_stage; then
            "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                ay 11 4 174 8 0 2 8 32 0 0 0 4 >/dev/null 2>&1
            _rc1=$?
            pause_120ms
            "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                ay 11 4 174 8 0 2 8 32 0 0 0 0 >/dev/null 2>&1
            _rc2=$?
            _can_rc="${_rc1}/${_rc2}"
        else
            _can_rc="no_busctl"
        fi
    fi

    log_sli "applied SLI mode=$_mode reason=$_reason vrSetISLA=$_oem_rc can4ae=$_can_rc"
    set_last "$_reason"
    echo "ok:$_mode"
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
    oem|can4ae)
        mkdir -p "$BASE" 2>/dev/null || true
        printf '%s\n' "$1" > "$FLAG"
        chmod 644 "$FLAG" 2>/dev/null || true
        command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$FLAG" 2>/dev/null || true
        sync 2>/dev/null || true
        start_watcher
        log_sli "mode set to: $1"
        # If car ignition is currently ON, apply immediately once as well
        if [ "$(query_ign_status)" = "1" ]; then
            apply_sli "enable" "$1" >/dev/null 2>&1 || true
        fi
        echo "$1"
        ;;
    off)
        rm -f "$FLAG" 2>/dev/null || true
        stop_watcher
        rm -f "$BUSCTL_STAGE" 2>/dev/null || true
        sync 2>/dev/null || true
        log_sli "mode set to: off (watcher stopped)"
        echo "off"
        ;;
    state)
        get_mode
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    last_event)
        if [ -f "$LASTF" ]; then
            head -n 1 "$LASTF" 2>/dev/null | tr -d '\r\n'
        else
            printf 'none'
        fi
        echo ""
        ;;
    trigger)
        _tm=${2:-$(get_mode)}
        [ "$_tm" = "off" ] && _tm="can4ae"
        apply_sli "manual_test" "$_tm"
        ;;
    restart)
        stop_watcher
        [ "$(get_mode)" != "off" ] && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$PGF" 2>/dev/null || true
        trap 'rm -f "$PGF"; kill 0 2>/dev/null || true; exit 0' TERM INT
        log_sli "==== SLI ignition watcher started (mode=$(get_mode)) ===="

        if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
            apply_sli "mock_boot" "$(get_mode)" >/dev/null 2>&1 || true
            while [ "$(get_mode)" != "off" ]; do sleep 10; done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi

        # Wait up to ~60s on cold boot for session D-Bus + ApplicationManager + AppSetup
        _w=0
        while [ "$_w" -lt 60 ]; do
            if load_session_bus && pidof ApplicationManager >/dev/null 2>&1 && pidof AppSetup >/dev/null 2>&1; then
                break
            fi
            sleep 1
            _w=$((_w + 1))
        done

        _last_ign=$(query_ign_status)
        if [ "$_last_ign" = "1" ] && [ "$(get_mode)" != "off" ]; then
            # Cold boot with ignition already ON: give camera/ISLA ECU 5s to finish CAN init,
            # send single-shot SLI + one +8s cold-boot confirmation, then go purely event-driven.
            (
                sleep 5
                if [ "$(get_mode)" != "off" ] && [ "$(query_ign_status)" != "0" ]; then
                    apply_sli "boot_ign_on" >/dev/null 2>&1 || true
                fi
                sleep 8
                if [ "$(get_mode)" != "off" ] && [ "$(query_ign_status)" != "0" ]; then
                    apply_sli "boot_confirm" >/dev/null 2>&1 || true
                fi
            ) </dev/null >/dev/null 2>&1 &
        fi

        if ! command -v dbus-monitor >/dev/null 2>&1; then
            log_sli "WARN: dbus-monitor unavailable - falling back to lightweight 5s ign_status edge check"
            while [ "$(get_mode)" != "off" ]; do
                _cur=$(query_ign_status)
                if [ "$_cur" = "1" ] && [ "$_last_ign" != "1" ]; then
                    _last_ign=1
                    (
                        sleep 5
                        [ "$(get_mode)" != "off" ] && [ "$(query_ign_status)" != "0" ] && apply_sli "ign_on" >/dev/null 2>&1 || true
                    ) </dev/null >/dev/null 2>&1 &
                elif [ "$_cur" = "0" ]; then
                    _last_ign=0
                fi
                sleep 5
            done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi

        while [ "$(get_mode)" != "off" ]; do
            if ! load_session_bus; then
                sleep 3
                continue
            fi
            _stf="$RUNDIR/sli.ign.$$"
            printf '%s\n' "${_last_ign:-0}" > "$_stf" 2>/dev/null || true
            dbus-monitor --session "type='signal',interface='com.lge.avn.appmanager.info',member='ign_status'" 2>>"$LOG" |
            while read -r _t1 _t2 _rest; do
                case "$_t1" in
                    signal)
                        case "$_t2 $_rest" in
                            *member=ign_status*) _expect=1 ;;
                            *) _expect=0 ;;
                        esac
                        ;;
                    int32)
                        [ "${_expect:-0}" = "1" ] || continue
                        _expect=0
                        _prev=$(cat "$_stf" 2>/dev/null || echo 0)
                        if [ "$_t2" = "1" ] && [ "$_prev" != "1" ]; then
                            printf '1\n' > "$_stf" 2>/dev/null || true
                            log_sli "ign_status transition 0 -> 1 detected; scheduling single-shot SLI in 5s"
                            (
                                sleep 5
                                if [ "$(get_mode)" != "off" ] && [ "$(query_ign_status)" != "0" ]; then
                                    apply_sli "ign_on" >/dev/null 2>&1 || true
                                fi
                            ) </dev/null >/dev/null 2>&1 &
                        elif [ "$_t2" = "0" ]; then
                            printf '0\n' > "$_stf" 2>/dev/null || true
                            log_sli "ign_status -> 0 (armed for next ignition ON)"
                        fi
                        ;;
                esac
            done
            _last_ign=$(cat "$_stf" 2>/dev/null || echo 0)
            rm -f "$_stf" 2>/dev/null || true
            [ "$(get_mode)" != "off" ] && sleep 3
        done

        rm -f "$PGF" 2>/dev/null || true
        log_sli "watcher ended"
        ;;
    *)
        echo "Usage: $0 {off|oem|can4ae|state|watcher_state|last_event|trigger|watch|restart}" >&2
        exit 2
        ;;
esac
