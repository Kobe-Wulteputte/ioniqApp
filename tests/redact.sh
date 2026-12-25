#!/bin/sh
# Shared reports must not hold Wi-Fi passwords, saved network names, the phone name or a VIN.
# All values are made up.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/iq" "$tmp/om/iap2"
hex(){ printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }
PSK='MadeUp-Pass42'; OLD='Older pass 77'; HOME_PSK='HomePass-99'; NET='Teststreet 12'
echo "$PSK" > "$tmp/om/iap2/ap.psk"
printf 'ssid=IONIQ6-CarPlay\npassphrase=%s\n' "$OLD" > "$tmp/om/iap2/boot.conf"
printf '%s\t%s\tWPA2\n' "$NET" "$HOME_PSK" > "$tmp/iq/wifi_saved.tsv"
cat > "$tmp/in" <<LOG
[    1.000] TX len=96 ff5a00604001010100404000405703$(hex "MadeUp-Pa")..
bplist-hex: 62706c6973743030$(hex "Testers iPhone")
dump $(hex "$HOME_PSK") $(hex "$OLD" | tr a-f A-F) $PSK
wifi_connect: ssid=[Unsaved Net] psk_len=11 ap_was_running=1
wifi_connect: connected to [Unsaved Net] ip=[192.168.1.5]
wpa_supplicant: Trying to associate with SSID '$NET'
ssid=Unsaved Net
nav road[Secret Oak St]
vin KM8ABCDEFGH123456 U5YABCDEFGH123456
LOG
bad="$PSK|$OLD|$HOME_PSK|$(hex MadeUp)|$(hex Older)|$(hex HomePass)|$(hex Testers)|$NET|Unsaved Net|Secret Oak|(KM8|U5Y)ABC"
grep -qiE "$bad" "$tmp/in"
COLLECT_RW_IQ="$tmp/iq" COLLECT_RW_OM="$tmp/om" COLLECT_RUN_OM="$tmp/run" COLLECT_TMP_DIR="$tmp" \
    sh backend/collect_logs.sh --redact-stdin < "$tmp/in" > "$tmp/out"
if grep -iE "$bad" "$tmp/out"; then exit 1; fi
grep -q 'TX len=96 ff5a00604001010100404000405703<HEX-REDACTED>' "$tmp/out"
grep -q 'psk_len=11 ap_was_running=1' "$tmp/out"
grep -q 'ip=\[192.168.1.5\]' "$tmp/out"
echo "redact: ok"
