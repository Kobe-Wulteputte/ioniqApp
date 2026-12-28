#!/bin/sh
# tests/evpanel.sh - Regression tests for Split-Screen EV Panel (#55 fast visible updates,
# #56 preserving graph history across >40 s off-screen keeper restarts, and clean stop reset).
set -eu

REPO=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
BOX_PID=""

cleanup() {
    if [ -n "$BOX_PID" ]; then
        kill "$BOX_PID" 2>/dev/null || true
    fi
    if [ -f "$TMP/evstats/pid" ]; then
        _kp=$(cat "$TMP/evstats/pid" 2>/dev/null || true)
        [ -n "$_kp" ] && { kill -TERM "-$_kp" 2>/dev/null || kill "$_kp" 2>/dev/null || true; }
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

export IONIQAPP_BASE="$TMP/base"
export IONIQAPP_DLTDIR="$TMP/dlt"
export IONIQ_EVSTATS_TMP="$TMP/evstats"
export IONIQ_PANELBOX="$TMP/box"
export IONIQAPP_BRIDGE_RUN="$TMP/bridge"
mkdir -p "$IONIQAPP_BASE" "$IONIQAPP_DLTDIR" "$IONIQ_EVSTATS_TMP" "$IONIQ_PANELBOX" "$IONIQAPP_BRIDGE_RUN"

# Minimal synthetic DLT trace producing soc=, kw=, ph=, kh= through the real digest pipeline
NOW_STAMP=$(date +%Y%m%d_%H%M%S)
cat > "$IONIQAPP_DLTDIR/dlt_offlinetrace.${NOW_STAMP}.dlt" <<'EOF'
debugCANFrame CAN ID: 0x2fc, Data: 00 00 18 00 00 00 00 a0
debugCANFrame CAN ID: 0x25c, Data: 00 00 00 00 e8 03 00 00
debugCANFrame CAN ID: 0x227, Data: 00 0a 00 00 00 00 00 00
debugCANFrame CAN ID: 0x253, Data: 00 00 00 00 00 0f 00 00
debugCANFrame CAN ID: 0x25c, Data: 00 00 00 00 b6 03 00 00
debugCANFrame CAN ID: 0x227, Data: 00 14 00 00 00 00 00 00
debugCANFrame CAN ID: 0x253, Data: 00 00 00 00 00 12 00 00
EOF

EV="$REPO/backend/ioniq-evpanel.sh"

# 1. Verify `once` produces real telemetry + power history (ph=)
ONCE_OUT=$(sh "$EV" once)
case "$ONCE_OUT" in
    *"soc=80"*) ;;
    *) fail "once did not decode soc=80: $ONCE_OUT" ;;
esac
case "$ONCE_OUT" in
    *"ph="*) ;;
    *) fail "once did not emit ph= graph series: $ONCE_OUT" ;;
esac

# While charging the last bar is the measured power into the battery, not the average of the energy counter
CHG_DLT="$TMP/dlt-chg"; mkdir -p "$CHG_DLT" "$TMP/evstats-chg"
printf 'debugCANFrame CAN ID: 0x5ae, Data: 00 20 00 00 00 00 00 00\ndebugCANFrame CAN ID: 0x2fc, Data: 00 00 10 00 00 00 00 8c\n' \
    > "$CHG_DLT/dlt_offlinetrace.${NOW_STAMP}.dlt"
last_bar() {
    printf '%s\nckw=69 ev=755.0 ea=91.0 pnet=64.2\n' "$1" > "$TMP/evstats-chg/evchg.cache"
    IONIQAPP_DLTDIR="$CHG_DLT" IONIQ_EVSTATS_TMP="$TMP/evstats-chg" sh "$EV" once | sed -n 's/.* ph=\([^ ]*\).*/\1/p' | sed 's/.*,//'
}
[ "$(last_bar "$(date +%s)")" = "-64.2" ] || fail "charging bar is not the power into the battery: $(last_bar "$(date +%s)")"
rm -rf "$TMP/evstats-chg"; mkdir -p "$TMP/evstats-chg"
[ "$(last_bar "$(($(date +%s) - 60))")" = "-" ] || fail "an old measured power was used for the bar"

# 2. Issue #55: `box` writes initial line with slow mode (no $FAST), then visible poll (`see.png`)
#    writes in fast mode ($FAST created) so keeper switches to the 3 s update cadence.
sh "$EV" box >/dev/null 2>&1 &
BOX_PID=$!

_w=0
while [ ! -s "$IONIQ_PANELBOX/line" ] && [ "$_w" -lt 40 ]; do
    sleep 0.1 2>/dev/null || sleep 1
    _w=$((_w + 1))
done
[ -s "$IONIQ_PANELBOX/line" ] || fail "box did not write initial line"
[ ! -f "$IONIQ_EVSTATS_TMP/fast" ] || fail "initial hidden box line should stay slow (must not create \$FAST)"

# Simulate widget becoming visible (IoniqSplitPanel.qml writing see.png)
printf 'PNG' > "$IONIQ_PANELBOX/see.png"
_w=0
while [ ! -f "$IONIQ_EVSTATS_TMP/fast" ] && [ "$_w" -lt 40 ]; do
    sleep 0.1 2>/dev/null || sleep 1
    _w=$((_w + 1))
done
[ -f "$IONIQ_EVSTATS_TMP/fast" ] || fail "visible see.png poll did not create \$FAST for 3 s keeper cadence (#55)"

# Stop box and reset so step 3 starts keeper in fast mode cleanly (no 10 s slow sleep)
kill "$BOX_PID" 2>/dev/null || true
wait "$BOX_PID" 2>/dev/null || true
BOX_PID=""
sh "$EV" stop
[ ! -e "$IONIQ_EVSTATS_TMP/state" ] || fail "stop did not clear state"
[ ! -e "$IONIQ_EVSTATS_TMP/line" ] || fail "stop did not clear line"

# 3. Issue #56: start keeper via fast `get`, let it settle to scan=0 with ph=,
#    simulate keeper exiting after >40 s off-screen, then verify returning (`get`)
#    preserves $OUT (ph= intact, NO scan=1 wipe) while respawning keeper.
COLD_LINE=$(sh "$EV" get)
case "$COLD_LINE" in
    *"scan=1"*|*"ph="*) ;;
    *) fail "unexpected cold start output: $COLD_LINE" ;;
esac

_w=0
while [ "$_w" -lt 100 ]; do
    if [ -s "$IONIQ_EVSTATS_TMP/state" ] && [ -s "$IONIQ_EVSTATS_TMP/line" ] && grep -q 'scan=0' "$IONIQ_EVSTATS_TMP/line" && grep -q 'ph=' "$IONIQ_EVSTATS_TMP/line"; then
        break
    fi
    sleep 0.1 2>/dev/null || sleep 1
    _w=$((_w + 1))
done
[ -s "$IONIQ_EVSTATS_TMP/state" ] || fail "keeper did not write state file"
[ -s "$IONIQ_EVSTATS_TMP/line" ] || fail "keeper did not write line file"
grep -q 'scan=0' "$IONIQ_EVSTATS_TMP/line" || fail "keeper did not settle to scan=0"
grep -q 'ph=' "$IONIQ_EVSTATS_TMP/line" || fail "keeper line missing ph= before idle exit"

OLD_PID=$(cat "$IONIQ_EVSTATS_TMP/pid" 2>/dev/null || true)
if [ -n "$OLD_PID" ]; then
    kill "$OLD_PID" 2>/dev/null || true
    sleep 0.2 2>/dev/null || sleep 1
fi
rm -f "$IONIQ_EVSTATS_TMP/pid"

RETURN_LINE=$(sh "$EV" get)
case "$RETURN_LINE" in
    *"scan=1"*) fail "returning after keeper exit emitted scan=1 wipe (#56): $RETURN_LINE" ;;
esac
case "$RETURN_LINE" in
    *"ph="*) ;;
    *) fail "returning after keeper exit lost ph= graph data (#56): $RETURN_LINE" ;;
esac
[ -s "$IONIQ_EVSTATS_TMP/pid" ] || fail "get did not respawn keeper after idle exit"

# 4. Clean stop so background keeper exits before next sub-tests
sh "$EV" stop
[ ! -e "$IONIQ_EVSTATS_TMP/state" ] || fail "stop did not clear state"
[ ! -e "$IONIQ_EVSTATS_TMP/line" ] || fail "stop did not clear line"

# 5. Issue #60: dbus-send mock verifies requestSetPowerConsumpTimer boolean:true on visible,
#    periodic refresh while visible, and boolean:false after idle hide.
DBUS_LOG="$TMP/dbus.log"
cat > "$TMP/mock-dbus-send" <<EOF
#!/bin/sh
printf '%s | %s\n' "\${DBUS_SESSION_BUS_ADDRESS:-}" "\$*" >> "$DBUS_LOG"
EOF
chmod 755 "$TMP/mock-dbus-send"
printf 'export DBUS_SESSION_BUS_ADDRESS="unix:path=/tmp/test-appmgr-bus"\n' > "$TMP/session.env"

IONIQAPP_DBUS_SEND="$TMP/mock-dbus-send" \
IONIQAPP_DBUS_ENV="$TMP/session.env" \
IONIQ_EVPANEL_REFRESH_POLLS=2 \
IONIQ_EVPANEL_IDLE_TICKS=2 \
sh "$EV" box >/dev/null 2>&1 &
BOX_PID=$!

_w=0
while [ ! -s "$IONIQ_PANELBOX/line" ] && [ "$_w" -lt 40 ]; do
    sleep 0.1 2>/dev/null || sleep 1
    _w=$((_w + 1))
done
[ -s "$IONIQ_PANELBOX/line" ] || fail "mock dbus box did not start"

# Trigger 3 visible polls (poll 1 -> initial true, poll 2 -> _polls=1, poll 3 -> _polls=2 -> refresh true)
for _p in 1 2 3; do
    printf 'PNG' > "$IONIQ_PANELBOX/see.png"
    _w=0
    while [ -e "$IONIQ_PANELBOX/see.png" ] && [ "$_w" -lt 40 ]; do
        sleep 0.1 2>/dev/null || sleep 1
        _w=$((_w + 1))
    done
done
# Wait for idle hide (2 ticks -> boolean:false)
_w=0
while [ "$_w" -lt 60 ]; do
    if grep -q 'boolean:false' "$DBUS_LOG" 2>/dev/null; then
        break
    fi
    sleep 0.1 2>/dev/null || sleep 1
    _w=$((_w + 1))
done

kill "$BOX_PID" 2>/dev/null || true
wait "$BOX_PID" 2>/dev/null || true
BOX_PID=""
sh "$EV" stop

TRUE_CNT=$(grep -c 'unix:path=/tmp/test-appmgr-bus | --session --type=signal /PhevInterface com\.lge\.hkmc\.avn\.appfunc\.appphev\.phevinterface\.requestSetPowerConsumpTimer boolean:true' "$DBUS_LOG" 2>/dev/null || echo 0)
FALSE_CNT=$(grep -c 'unix:path=/tmp/test-appmgr-bus | --session --type=signal /PhevInterface com\.lge\.hkmc\.avn\.appfunc\.appphev\.phevinterface\.requestSetPowerConsumpTimer boolean:false' "$DBUS_LOG" 2>/dev/null || echo 0)
[ "$TRUE_CNT" -ge 2 ] || fail "expected >=2 boolean:true signals (initial + refresh), got $TRUE_CNT ($(cat "$DBUS_LOG" 2>/dev/null || true))"
[ "$FALSE_CNT" -ge 1 ] || fail "expected >=1 boolean:false signal on idle hide, got $FALSE_CNT ($(cat "$DBUS_LOG" 2>/dev/null || true))"

# 6. Issue #60: kwage= emitted + IONIQ 6 257-only (0x09425502) electronics Wh integration when
#    258 (0x09425503) is absent, vs exact 258 (no double-counting) when 258 IS present.
rm -rf "$IONIQAPP_DLTDIR"/* "$IONIQ_EVSTATS_TMP"/*
# 6a. 257-only (IONIQ 6 can0): two DLT files 60 s apart with elw=600 W (0x3c * 10) -> ~10 Wh integrated
cat > "$IONIQAPP_DLTDIR/dlt_offlinetrace.20261227_100000.dlt" <<'EOF'
debugCANFrame CAN ID: 0x9425003, Data: 00 00 00 ed 00 14 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
EOF
cat > "$IONIQAPP_DLTDIR/dlt_offlinetrace.20261227_100100.dlt" <<'EOF'
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
EOF
OUT_257=$(sh "$EV" once)
case "$OUT_257" in
    *"kwage="*) ;;
    *) fail "once did not emit kwage= (#60): $OUT_257" ;;
esac
EL_257=$(printf '%s\n' "$OUT_257" | sed -n 's/.* el=\([0-9]*\).*/\1/p')
[ -n "$EL_257" ] && [ "$EL_257" -ge 5 ] && [ "$EL_257" -le 15 ] || fail "expected integrated el=5..15 Wh from 257-only trace, got '${EL_257:-empty}' ($OUT_257)"

# 6b. When 258 (0x09425503) IS present (e.g. b[1]=0x0a -> 100 Wh), 257 must NOT double-count
cat > "$IONIQAPP_DLTDIR/dlt_offlinetrace.20261227_100000.dlt" <<'EOF'
debugCANFrame CAN ID: 0x9425503, Data: 0a 00 00 00 00 00 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
EOF
cat > "$IONIQAPP_DLTDIR/dlt_offlinetrace.20261227_100100.dlt" <<'EOF'
debugCANFrame CAN ID: 0x9425502, Data: 00 00 00 3c 00 00 00 00
debugCANFrame CAN ID: 0x9425503, Data: 0a 00 00 00 00 00 00 00
EOF
OUT_258=$(sh "$EV" once)
EL_258=$(printf '%s\n' "$OUT_258" | sed -n 's/.* el=\([0-9]*\).*/\1/p')
[ "$EL_258" = "100" ] || fail "expected exact el=100 Wh with 258 present (no double-count), got '${EL_258:-empty}' ($OUT_258)"

sh "$EV" stop

echo "evpanel.sh: ALL PASS"
