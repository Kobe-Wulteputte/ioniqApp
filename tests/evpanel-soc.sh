#!/bin/sh
# IONIQ 6: the trace log only has the charge when it changes, so after charging the panel must show
# the charge of the running addioCable bridge.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/base" "$tmp/dlt" "$tmp/t" "$tmp/br"
export IONIQAPP_BASE="$tmp/base" IONIQAPP_DLTDIR="$tmp/dlt" IONIQ_EVSTATS_TMP="$tmp/t" \
    IONIQ_PANELBOX="$tmp/box" IONIQAPP_BRIDGE_RUN="$tmp/br"
panel(){ sh backend/ioniq-evpanel.sh "$@" 2>/dev/null; }
# $1 = CAN ID of the frame with 60 % charge in the trace
trace(){
    printf 'x CAN ID: 0x%s, DLC: 8, Data: 00 00 0e 00 00 00 00 78\n' "$1" \
        > "$tmp/dlt/dlt_offlinetrace.20261224_100000.dlt"
    panel once > "$tmp/t/line"
    grep -q ' soc=60 ' "$tmp/t/line"
    sed -i 's/$/ tsoc=80/' "$tmp/t/line"
    mv "$tmp/t/once" "$tmp/t/state"
    echo $$ > "$tmp/t/pid"
}
has(){ case " $(panel get slow) " in *" $1 "*) ;; *) echo "expected $1: $(panel get slow)"; exit 1 ;; esac; }

trace 0bc2fa02
has soc=60
echo 100.0 > "$tmp/br/ev-soc"
echo $$ > "$tmp/br/pid"
has soc=100.0
has tsoc=80
# A bridge that no longer runs can have an old charge itself
sh -c 'echo $$' > "$tmp/br/pid"
has soc=60
# Other cars send the charge often, so the trace is right
echo $$ > "$tmp/br/pid"
trace 000002fc
has soc=60
echo "evpanel-soc: ok"
