#!/bin/sh
# ioniq-vehicle.sh - Tells electric cars from petrol, diesel and hybrid ones; sourced by the other scripts, not run directly.
# Hyundai starts its own apps with the car's powertrain ("-et:8" = electric, 0 = petrol / diesel, 16 / 24 = hybrid),
# the same signal addioCable uses. The caller sets BASE and SETTINGS_FILE.

# launch_arg NAME: value of "-NAME:value" in the command line of Hyundai's apps, empty when they are not running
launch_arg() {
    for _p in $(pidof AppHomeScreen 2>/dev/null) $(pidof ApplicationManager 2>/dev/null); do
        _la=$(tr '\0' '\n' 2>/dev/null < "/proc/$_p/cmdline" | sed -n "s/^-$1:\([0-9][0-9.x]*\)$/\1/p" | sed -n '1p')
        [ -n "$_la" ] && { echo "$_la"; return; }
    done
}

# Powertrain code. The last one seen is kept in $BASE/vehicle_et for boot, when Hyundai's apps are not running yet.
vehicle_et() {
    _et=$(launch_arg et)
    case "$_et" in *[!0-9]*) _et="" ;; esac
    _seen=$(sed -n 's/^\([0-9][0-9]*\)$/\1/p' "$BASE/vehicle_et" 2>/dev/null | sed -n '1p')
    if [ -n "$_et" ] && [ "$_et" != "$_seen" ]; then
        printf '%s\n' "$_et" > "$BASE/vehicle_et" 2>/dev/null || true
        chmod 644 "$BASE/vehicle_et" 2>/dev/null || true
        chsmack -a '_' "$BASE/vehicle_et" 2>/dev/null || true
    fi
    echo "${_et:-$_seen}"
}

# Sets VEHICLE_SETTING (auto | ev | other), VEHICLE_TYPE (what was detected) and VEHICLE_EV (true | false).
# An unknown car counts as electric, so nothing disappears unless the car says it is not.
detect_vehicle() {
    VEHICLE_SETTING=$(sed -n 's/^VEHICLE=//p' "$SETTINGS_FILE" 2>/dev/null | tr -d '\r' | sed -n '1p')
    case "$VEHICLE_SETTING" in ev|other) ;; *) VEHICLE_SETTING=auto ;; esac
    case "$(vehicle_et)" in
        '')    VEHICLE_TYPE=unknown ;;
        8)     VEHICLE_TYPE=ev ;;
        0)     VEHICLE_TYPE=combustion ;;
        16|24) VEHICLE_TYPE=hybrid ;;
        *)     VEHICLE_TYPE=other ;;
    esac
    case "$VEHICLE_SETTING:$VEHICLE_TYPE" in
        ev:*|auto:ev|auto:unknown) VEHICLE_EV=true ;;
        *)                         VEHICLE_EV=false ;;
    esac
}

has_ev_features() {
    detect_vehicle
    [ "$VEHICLE_EV" = "true" ]
}
