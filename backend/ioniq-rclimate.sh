#!/bin/sh
# ioniq-rclimate.sh - Auto-heat front seats during Bluelink remote climate when cold (Gen5W_L 3GEN).
# Watches DLT for TmsRemoteApp (/evc/startFATC) + [Climate]DoorState and sends CAN 0x4A2
# (ff ff ff ff <lvl<<4|lvl> ff ff ff, level 6=Low, 7=Med, 8=High) via micom UART (/dev/ttyS1).
# Resets to all-FF neutral frame on /evc/startFATC/stop or IGN3[0].
# Usage: ioniq-rclimate.sh {seats off|6|7|8 | log on|off | seatstate | logstate | watch | restart}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
BIN="$BASE/bin"
LOGDIR="$BASE/logs"
RUNDIR=/run/ioniqapp
DLT=${IONIQAPP_DLTDIR:-/log_data/dltlog}
TTY=${IONIQAPP_TTY:-/dev/ttyS1}
mkdir -p "$LOGDIR" "$RUNDIR" 2>/dev/null || { LOGDIR=/tmp; RUNDIR=/tmp; }

LOG="$LOGDIR/remote-climate.log"
LOG_FLAG="$BASE/rclimate_log"
SEAT_FLAG="$BASE/rclimate_seats"
PGF="$RUNDIR/rclimate.pgid"
IDX="$RUNDIR/rclimate.idx"
MAXF="$RUNDIR/rclimate.max"
ST="$RUNDIR/rclimate.st"
NEW="$RUNDIR/rclimate.new"

PAT='\[RSC\]|\[REQUEST\]|\[Climate\]|\[POWER\]|\[CAR_IF\]|SHVU|SeatHeat|seatheatopt|HeatVent|Seat/Vent|RemoteService|Teleheating|TeleSeat|04 a2 08|00 3d 08'

log_rc() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 0)" "$*" >> "$LOG" 2>/dev/null || true
    chsmack -a '_' "$LOG" 2>/dev/null || true
}

trim_log() {
    _lines=$(wc -l < "$LOG" 2>/dev/null || echo 0)
    if [ "$_lines" -gt 2500 ]; then
        tail -n 1500 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null || true
        chsmack -a '_' "$LOG" 2>/dev/null || true
    fi
}

is_running() {
    [ -f "$PGF" ] || return 1
    _p=$(cat "$PGF" 2>/dev/null || echo "")
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && grep -q 'ioniq-rclimate' "/proc/$_p/cmdline" 2>/dev/null
}

seat_level() {
    [ -f "$SEAT_FLAG" ] || { echo "off"; return; }
    case "$(cat "$SEAT_FLAG" 2>/dev/null | tr -d '\r\n')" in
        6) echo "6" ;;
        7) echo "7" ;;
        8) echo "8" ;;
        *) echo "off" ;;
    esac
}

log_enabled() {
    [ -f "$LOG_FLAG" ] && echo "on" || echo "off"
}

should_watch() {
    [ -f "$LOG_FLAG" ] || [ "$(seat_level)" != "off" ]
}

# Send CAN 0x4A2 in micommanager UART wire form using pure POSIX octal escapes
tx4a2() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ] || [ ! -c "$TTY" ]; then
        log_rc "SEATS (sim): TX 0x4A2 $*"
        return 0
    fi
    x=0
    seq=""
    for b in 170 4 0 11 4 162 8 "$@"; do
        x=$((x ^ b))
        seq="$seq$(printf '\\%03o' "$b")"
    done
    seq="$seq$(printf '\\%03o' "$x")"
    printf "$seq" > "$TTY" 2>/dev/null || { log_rc "SEATS ERROR: write to $TTY failed"; return 1; }
    log_rc "SEATS: sent 0x4A2 $*"
    [ -x "$BIN/ioniq-canlog.sh" ] && /bin/sh "$BIN/ioniq-canlog.sh" mark "rclimate TX 0x4A2 $*" >/dev/null 2>&1 || true
}

seats_on() {
    lvl=$(seat_level)
    case "$lvl" in
        6) byte=102 ;; # 0x66
        7) byte=119 ;; # 0x77
        8) byte=136 ;; # 0x88
        *) return 1 ;;
    esac
    tx4a2 255 255 255 255 "$byte" 255 255 255 || true
    sleep 2
    tx4a2 255 255 255 255 "$byte" 255 255 255 || true
}

seats_neutral() {
    tx4a2 255 255 255 255 255 255 255 255 || true
}

extract_field() {
    printf '%s\n' "$2" | sed -n "s/.*[ ,:]$1\[\([0-9a-fA-F]*\)\].*/\1/p"
}

act_on_lines() {
    [ -s "$NEW" ] || return 0
    while IFS= read -r l; do
        st=$(cat "$ST" 2>/dev/null || echo "idle")
        case "$l" in
            *"Remote Start URI[/evc/startFATC/stop]"*)
                [ "$st" = "sent" ] && { log_rc "SEATS: remote climate stopped -> neutral frame"; seats_neutral; }
                echo "idle" > "$ST"
                ;;
            *"Remote Start URI[/evc/startFATC]"*)
                echo "start" > "$ST"
                ;;
            *"Center Receive Data :"*)
                [ "$st" = "start" ] || continue
                sd=$(extract_field seatdrv "$l"); sa=$(extract_field seatast "$l")
                sl=$(extract_field seatrl "$l");  sr=$(extract_field seatrr "$l")
                h=$(extract_field heating1 "$l"); df=$(extract_field defrost "$l")
                if [ "$(seat_level)" = "off" ]; then
                    echo "idle" > "$ST"
                elif [ "${sd:-0}${sa:-0}${sl:-0}${sr:-0}" != "0000" ]; then
                    log_rc "SEATS: Bluelink requested seats ($sd $sa $sl $sr) - leaving to car"
                    echo "idle" > "$ST"
                elif [ "${h:-0}" != "0" ] || [ "${df:-0}" != "0" ]; then
                    log_rc "SEATS: cold remote climate (heating1=$h defrost=$df) -> arming front seats level $(seat_level)"
                    echo "want" > "$ST"
                else
                    log_rc "SEATS: remote climate without heating/defrost -> seats left off"
                    echo "idle" > "$ST"
                fi
                ;;
            *"[Climate]DoorState["*)
                if [ "$st" = "want" ]; then
                    seats_on
                    echo "sent" > "$ST"
                fi
                ;;
            *"[POWER]0x8340 "*"IGN3[0]"*)
                [ "$st" = "sent" ] && { log_rc "SEATS: IGN3 off -> neutral frame"; seats_neutral; }
                case "$st" in sent|want) echo "idle" > "$ST" ;; esac
                ;;
        esac
    done < "$NEW"
    : > "$NEW"
}

scan_dlt() {
    command -v dlt-convert >/dev/null 2>&1 || return 0
    ls "$DLT"/*.dlt >/dev/null 2>&1 || return 0
    _cur=$(cat "$IDX" 2>/dev/null || echo "")
    set -- $_cur
    lf=${1:-}; li=${2:--1}
    files=""
    if [ -n "$lf" ]; then
        files=$(ls "$DLT"/*.dlt 2>/dev/null | IQ_L="$lf" awk '{n=$0; sub(/.*\//,"",n); if (n >= ENVIRON["IQ_L"]) print}')
    fi
    [ -n "$files" ] || files=$(ls "$DLT"/*.dlt 2>/dev/null | tail -n 3)
    for f in $files; do
        k=${f##*/}
        last=-1
        [ "$k" = "$lf" ] && last=$li
        if grep -a -q -E "$PAT" "$f" 2>/dev/null; then
            dlt-convert -a "$f" 2>/dev/null | IQ_LAST="$last" IQ_MAXF="$MAXF" awk '
                BEGIN { l = ENVIRON["IQ_LAST"] + 0; m = l }
                $1 ~ /^[0-9]+$/ && $2 ~ /^20[0-9][0-9]\// {
                    if ($1 + 0 <= l) next
                    if ($1 + 0 > m) m = $1 + 0
                    s = $0; i = index(s, " V "); if (i) s = substr(s, i + 5); else next
                    if ($7 == "TMSS") {
                        if (s !~ /\[RSC\]|\[REQUEST\]|\[Climate\]|\[POWER\]|\[CAR_IF\]|SHVU|SeatHeat|seatheatopt|HeatVent|Seat\/Vent|RemoteService|Teleheating|TeleSeat/) next
                        if (!sub(/^\[\[REMOTE\]/, "", s)) sub(/^\[/, "", s)
                    } else if (index(s, "WRITE Data(")) {
                        if (s !~ /aa 04 00 0b (04 a2|00 3d) 08/) next
                        sub(/^\[/, "", s); s = "TX " s
                    } else next
                    sub(/\]$/, "", s); d = $2; gsub(/\//, "-", d); split($3, t, ".")
                    print d " " t[1] "  " s
                }
                END { print m > ENVIRON["IQ_MAXF"] }
            ' > "$NEW.t" 2>/dev/null || true
            if [ -s "$NEW.t" ]; then
                [ -f "$LOG_FLAG" ] && cat "$NEW.t" >> "$LOG" 2>/dev/null || true
                cat "$NEW.t" >> "$NEW" 2>/dev/null || true
            fi
            rm -f "$NEW.t" 2>/dev/null || true
            printf '%s %s\n' "$k" "$(cat "$MAXF" 2>/dev/null || echo -1)" > "$IDX"
        else
            [ "$k" = "$lf" ] || printf '%s -1\n' "$k" > "$IDX"
        fi
    done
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

case "${1:-seatstate}" in
    seats)
        case "${2:-off}" in
            6|7|8)
                printf '%s\n' "$2" > "$SEAT_FLAG"
                chmod 644 "$SEAT_FLAG" 2>/dev/null || true
                chsmack -a '_' "$SEAT_FLAG" 2>/dev/null || true
                sync 2>/dev/null || true
                start_watcher
                log_rc "==== front seat auto-heat on remote climate: ON (level $2) ===="
                echo "$2"
                ;;
            *)
                rm -f "$SEAT_FLAG" 2>/dev/null || true
                sync 2>/dev/null || true
                log_rc "==== front seat auto-heat on remote climate: OFF ===="
                should_watch || stop_watcher
                echo "off"
                ;;
        esac
        ;;
    log)
        case "${2:-off}" in
            on|1|true)
                printf '1\n' > "$LOG_FLAG"
                chmod 644 "$LOG_FLAG" 2>/dev/null || true
                chsmack -a '_' "$LOG_FLAG" 2>/dev/null || true
                sync 2>/dev/null || true
                start_watcher
                log_rc "==== remote climate logging: ON ===="
                echo "on"
                ;;
            *)
                rm -f "$LOG_FLAG" 2>/dev/null || true
                sync 2>/dev/null || true
                log_rc "==== remote climate logging: OFF ===="
                should_watch || stop_watcher
                echo "off"
                ;;
        esac
        ;;
    seatstate)
        seat_level
        ;;
    logstate)
        log_enabled
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    restart)
        stop_watcher
        should_watch && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        chsmack -a '_' "$PGF" 2>/dev/null || true
        trap 'rm -f "$PGF"; exit 0' TERM INT
        log_rc "==== remote-climate watcher started (seats=$(seat_level), log=$(log_enabled)) ===="
        : > "$NEW"
        [ "$(cat "$ST" 2>/dev/null || echo "")" = "sent" ] || echo "idle" > "$ST"
        prev=$(date +%s 2>/dev/null || echo 0)
        while should_watch; do
            scan_dlt
            act_on_lines
            trim_log
            sleep 5
            now=$(date +%s 2>/dev/null || echo 0)
            [ $((now - prev)) -gt 60 ] && log_rc "==== woke up after $((now - prev))s ===="
            prev=$now
        done
        rm -f "$PGF" 2>/dev/null || true
        log_rc "watcher stopped"
        ;;
    *)
        echo "Usage: $0 {seats off|6|7|8|log on|off|seatstate|logstate|watcher_state|watch|restart}" >&2
        exit 2
        ;;
esac
