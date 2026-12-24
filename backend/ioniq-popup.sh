#!/bin/sh
# ioniq-popup.sh - Native Hyundai Gen5W system toast/pop-up via NotificationManager session D-Bus.
# Usage: ioniq-popup.sh "<title>" "<text>" [duration_ms]
# Uses NotifySystemPopupRequest (type 250) on com.lge.hkmc.avn.appfunc.NotificationManager.
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
LOGDIR="$BASE/logs"
mkdir -p "$LOGDIR" 2>/dev/null || { LOGDIR=/tmp; }
LOG="$LOGDIR/popup.log"

TITLE=$(printf '%s' "${1:-IONIQ Control}" | cut -c1-100)
BODY=$(printf '%s' "${2:-}" | cut -c1-380)
MS=${3:-6000}
case "$MS" in ''|*[!0-9]*) MS=6000 ;; esac
WAIT=${IQ_POPUP_WAIT:-12}
case "$WAIT" in ''|*[!0-9]*) WAIT=12 ;; esac

log_p() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG" 2>/dev/null || true
    chsmack -a '_' "$LOG" 2>/dev/null || true
}

le32() {
    printf '%d,%d,%d,%d' "$(($1 & 255))" "$(($1 >> 8 & 255))" "$(($1 >> 16 & 255))" "$(($1 >> 24 & 255))"
}

str_bytes() {
    printf '%s' "$1" | od -An -v -tu1 2>/dev/null | tr -s ' \t\r\n' ',' | sed 's/^,//; s/,$//'
}

if [ -f /tmp/session_appmgr.env ]; then
    . /tmp/session_appmgr.env 2>/dev/null || true
fi
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -f /tmp/session_appmgr ]; then
    DBUS_SESSION_BUS_ADDRESS=$(cat /tmp/session_appmgr 2>/dev/null || echo "")
fi
export DBUS_SESSION_BUS_ADDRESS

tlen=$(printf '%s' "$TITLE" | wc -c | tr -d ' ')
blen=$(printf '%s' "$BODY" | wc -c | tr -d ' ')
# keyID 2001 in noti_popup.xml is ENUMS::E_Type_D (buttonless toast) with empty title/body
# overrides AND keyNormalPriority=200000 (> 89999), enabling typeD.qml's closePopupWhenPressOut
# so tapping anywhere on screen dismisses the toast instead of swallowing touches.
payload="$(le32 1),$(le32 1),$(le32 0),$(le32 2001),$(le32 "$MS"),$(le32 "$tlen"),$(le32 "$blen"),$(le32 0),$(le32 0),$(le32 0)"
tb=$(str_bytes "$TITLE")
bb=$(str_bytes "$BODY")
[ -n "$tb" ] && payload="$payload,$tb"
[ -n "$bb" ] && payload="$payload,$bb"

if ! command -v dbus-send >/dev/null 2>&1 || [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
    log_p "MOCK/NO-DBUS: '$TITLE' / '$BODY' (${MS} ms)"
    exit 0
fi

i=0
last_err=""
while [ "$i" -lt "$WAIT" ]; do
    if r=$(dbus-send --session --print-reply --reply-timeout=3000 \
        --dest=com.lge.hkmc.avn.appfunc.NotificationManager \
        /com/lge/hkmc/avn/appfunc/notification \
        com.lge.hkmc.avn.appfunc.appInterface.NotifySystemPopupRequest \
        int32:250 "array:byte:$payload" 2>&1); then
        log_p "shown: '$TITLE' / '$BODY' (${MS} ms)"
        exit 0
    fi
    last_err=$(printf '%s\n' "$r" | tail -n 1)
    i=$((i + 1))
    [ "$i" -lt "$WAIT" ] && sleep 1
done

log_p "FAILED after $i tries: '$TITLE' / '$BODY': $last_err"
exit 1
