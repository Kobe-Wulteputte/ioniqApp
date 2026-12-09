#!/bin/sh
# ioniqapp-ctl.sh - Root system controller for IONIQ Control (Gen5W_L 260128).
# Invoked by ioniqappd with parameters passed ONLY via environment variables:
#   IQ_ACTION, IQ_SSID, IQ_PSK, IQ_USE_SAVED, IQ_EXTRA, IONIQAPP_MOCK
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

ACTION=${1:-${IQ_ACTION:-status}}
BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
if ! mkdir -p "$BASE" 2>/dev/null || [ ! -w "$BASE" ]; then
    BASE=/tmp/ioniqapp-data
    mkdir -p "$BASE" 2>/dev/null || true
fi
SAVED_FILE="$BASE/wifi_saved.tsv"
SETTINGS_FILE="$BASE/settings.conf"
LOG_FILE="/tmp/ioniqapp.log"
LOCK_DIR="/tmp/ioniqapp-wifi.lock"
WPA_CTRL="/tmp/wpa_ctrl"
IAP2_RUN="/run/iap2bt"
SSH_PORT=2222
LAN_DIR=/rw_data/lan
SINON_HOME=/tmp/sinon-home

log() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG_FILE" 2>/dev/null
}

jesc() {
    printf '%s' "$1" | awk '
        BEGIN { RS=""; ORS="" }
        {
            gsub(/\\/, "\\\\")
            gsub(/"/, "\\\"")
            gsub(/\r/, "")
            gsub(/\t/, "\\t")
            gsub(/\n/, "\\n")
            printf "%s", $0
        }
    '
}

wesc() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

first_wl() {
    ls /sys/class/net 2>/dev/null | grep -E '^wl' | sed -n '1p'
}

freq_to_chan() {
    f=$1
    if [ -z "$f" ] || [ "$f" = "0" ]; then echo 0; return; fi
    if [ "$f" -ge 2412 ] && [ "$f" -le 2472 ]; then
        echo $(( (f - 2407) / 5 ))
    elif [ "$f" -eq 2484 ]; then
        echo 14
    elif [ "$f" -ge 5180 ] && [ "$f" -le 5885 ]; then
        echo $(( (f - 5000) / 5 ))
    else
        echo 0
    fi
}

dbm_to_bars() {
    s=$1
    if [ -z "$s" ]; then echo 0; return; fi
    if [ "$s" -ge -55 ]; then echo 4
    elif [ "$s" -ge -67 ]; then echo 3
    elif [ "$s" -ge -78 ]; then echo 2
    elif [ "$s" -ge -88 ]; then echo 1
    else echo 0
    fi
}

shq() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

saved_has() {
    [ -f "$SAVED_FILE" ] || return 1
    IQ_MATCH="$1" awk -F '\t' '$1 == ENVIRON["IQ_MATCH"] { found=1; exit } END { exit !found }' "$SAVED_FILE" 2>/dev/null
}

saved_get_psk() {
    [ -f "$SAVED_FILE" ] || return 1
    IQ_MATCH="$1" awk -F '\t' '$1 == ENVIRON["IQ_MATCH"] { print $2; exit }' "$SAVED_FILE" 2>/dev/null
}

saved_put() {
    s=$1; p=$2; sec=${3:-WPA2}
    mkdir -p "$BASE" 2>/dev/null
    tmp="$SAVED_FILE.tmp.$$"
    if [ -f "$SAVED_FILE" ]; then
        if ! IQ_MATCH="$s" awk -F '\t' '$1 != ENVIRON["IQ_MATCH"] { print }' "$SAVED_FILE" > "$tmp" 2>/dev/null; then
            rm -f "$tmp" 2>/dev/null
            return 1
        fi
    else
        : > "$tmp"
    fi
    printf '%s\t%s\t%s\n' "$s" "$p" "$sec" >> "$tmp" || { rm -f "$tmp" 2>/dev/null; return 1; }
    chmod 600 "$tmp" 2>/dev/null
    mv -f "$tmp" "$SAVED_FILE" 2>/dev/null
    sync 2>/dev/null || true
}

saved_del() {
    [ -f "$SAVED_FILE" ] || return 0
    tmp="$SAVED_FILE.tmp.$$"
    if IQ_MATCH="$1" awk -F '\t' '$1 != ENVIRON["IQ_MATCH"] { print }' "$SAVED_FILE" > "$tmp" 2>/dev/null; then
        chmod 600 "$tmp" 2>/dev/null
        mv -f "$tmp" "$SAVED_FILE" 2>/dev/null
        sync 2>/dev/null || true
    else
        rm -f "$tmp" 2>/dev/null
    fi
}

emit_saved_json() {
    if [ ! -f "$SAVED_FILE" ]; then
        printf '{"ok":true,"networks":[]}\n'
        return
    fi
    awk -F '\t' '
        function jesc(str,    t) {
            t = str
            gsub(/\\/, "\\\\", t)
            gsub(/"/, "\\\"", t)
            gsub(/\r/, "", t)
            return t
        }
        BEGIN { printf "{\"ok\":true,\"networks\":["; first = 1 }
        $1 != "" {
            if (!first) printf ","
            first = 0
            sec = ($3 != "") ? $3 : ($2 != "" ? "WPA2" : "OPEN")
            has_psk = ($2 != "") ? "true" : "false"
            printf "{\"ssid\":\"%s\",\"security\":\"%s\",\"has_psk\":%s}", jesc($1), jesc(sec), has_psk
        }
        END { printf "]}\n" }
    ' "$SAVED_FILE" 2>/dev/null || printf '{"ok":true,"networks":[]}\n'
}

get_lang() {
    l="it"
    if [ -f "$SETTINGS_FILE" ]; then
        _v=$(sed -n 's/^LANG=//p' "$SETTINGS_FILE" 2>/dev/null | tr -d '\r' | sed -n '1p')
        case "$_v" in en|it) l="$_v" ;; esac
    fi
    echo "$l"
}

cmd_set_lang() {
    l=${IQ_LANG:-it}
    case "$l" in
        en|it) ;;
        *) printf '{"ok":false,"error":"invalid_lang","message":"Unsupported language."}\n'; return ;;
    esac
    mkdir -p "$BASE" 2>/dev/null || true
    printf 'LANG=%s\n' "$l" > "$SETTINGS_FILE"
    chmod 644 "$SETTINGS_FILE" 2>/dev/null || true
    chsmack -a '_' "$SETTINGS_FILE" 2>/dev/null || true
    sync 2>/dev/null || true
    if [ "$l" = "en" ]; then
        printf '{"ok":true,"lang":"en","message":"Language set to English."}\n'
    else
        printf '{"ok":true,"lang":"it","message":"Lingua impostata su Italiano."}\n'
    fi
}

confirm_skip_enabled() {
    [ -f "$BASE/skip_confirm" ]
}

confirm_is_bound() {
    grep -q ' /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml ' /proc/mounts 2>/dev/null
}

cmd_confirm_enable() {
    mkdir -p "$BASE" 2>/dev/null || true
    printf '1\n' > "$BASE/skip_confirm"
    chmod 644 "$BASE/skip_confirm" 2>/dev/null || true
    chsmack -a '_' "$BASE/skip_confirm" 2>/dev/null || true
    [ -x "$BASE/bin/ioniqapp-boot.sh" ] && /bin/sh "$BASE/bin/ioniqapp-boot.sh" bind-confirm >/dev/null 2>&1 || true
    sync 2>/dev/null || true
    log "confirm_enable: skip_confirm enabled (bound=$(confirm_is_bound && echo 1 || echo 0))"
    if [ "$(get_lang)" = "en" ]; then
        printf '{"ok":true,"skip_enabled":true,"message":"Auto-confirm enabled for every boot."}\n'
    else
        printf '{"ok":true,"skip_enabled":true,"message":"Auto-conferma avviso sicurezza attivata ad ogni avvio."}\n'
    fi
}

cmd_confirm_disable() {
    rm -f "$BASE/skip_confirm" 2>/dev/null || true
    [ -x "$BASE/bin/ioniqapp-boot.sh" ] && /bin/sh "$BASE/bin/ioniqapp-boot.sh" unbind-confirm >/dev/null 2>&1 || true
    sync 2>/dev/null || true
    log "confirm_disable: skip_confirm disabled"
    if [ "$(get_lang)" = "en" ]; then
        printf '{"ok":true,"skip_enabled":false,"message":"Auto-confirm disabled (stock disclaimer restored)."}\n'
    else
        printf '{"ok":true,"skip_enabled":false,"message":"Auto-conferma disattivata (schermata originale ripristinata)."}\n'
    fi
}

# ============================================================================
# MOCK MODE (for VM visual/touch testing where no physical BCM4359 radio exists)
# ============================================================================
MOCK_STATE=/tmp/ioniqapp-mock.env

mock_init() {
    if [ ! -f "$MOCK_STATE" ]; then
        cat > "$MOCK_STATE" <<'EOF'
M_CP_AUTO=1
M_CP_AP=1
M_CP_SHIM=1
M_SSH=1
M_WIFI_MODE=ap
M_WIFI_SSID="IONIQ6-CarPlay"
M_WIFI_BSSID="00:92:a5:5d:5b:5e"
M_WIFI_IP="192.168.68.150"
M_WIFI_GW="192.168.68.1"
M_WIFI_FREQ=5745
M_WIFI_SIG=-44
M_WIFI_SEC="WPA2-PSK"
EOF
    fi
    . "$MOCK_STATE"
}

mock_save() {
    {
        printf 'M_CP_AUTO=%s\n' "${M_CP_AUTO:-0}"
        printf 'M_CP_AP=%s\n' "${M_CP_AP:-0}"
        printf 'M_CP_SHIM=%s\n' "${M_CP_SHIM:-1}"
        printf 'M_SSH=%s\n' "${M_SSH:-0}"
        printf 'M_WIFI_MODE=%s\n' "$(shq "${M_WIFI_MODE:-disconnected}")"
        printf 'M_WIFI_SSID=%s\n' "$(shq "${M_WIFI_SSID:-}")"
        printf 'M_WIFI_BSSID=%s\n' "$(shq "${M_WIFI_BSSID:-}")"
        printf 'M_WIFI_IP=%s\n' "$(shq "${M_WIFI_IP:-}")"
        printf 'M_WIFI_GW=%s\n' "$(shq "${M_WIFI_GW:-}")"
        printf 'M_WIFI_FREQ=%s\n' "${M_WIFI_FREQ:-0}"
        printf 'M_WIFI_SIG=%s\n' "${M_WIFI_SIG:-0}"
        printf 'M_WIFI_SEC=%s\n' "$(shq "${M_WIFI_SEC:-}")"
    } > "$MOCK_STATE"
}

run_mock() {
    mock_init
    case "$ACTION" in
        status)
            ch=$(freq_to_chan "$M_WIFI_FREQ")
            bars=$(dbm_to_bars "$M_WIFI_SIG")
            up=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 120)
            hn=$(hostname 2>/dev/null || echo Gen5W-VM)
            conn=false
            [ "$M_WIFI_MODE" = "ap" ] || [ "$M_WIFI_MODE" = "client" ] && conn=true
            cp_auto_b=false; [ "$M_CP_AUTO" = "1" ] && cp_auto_b=true
            cp_ap_b=false; [ "$M_CP_AP" = "1" ] && cp_ap_b=true
            cp_shim_b=false; [ "$M_CP_SHIM" = "1" ] && cp_shim_b=true
            cp_rb_b=false; [ "$M_CP_AUTO" = "1" ] && [ "$M_CP_SHIM" = "0" ] && cp_rb_b=true
            ssh_b=false; [ "$M_SSH" = "1" ] && ssh_b=true
            cur_lang=$(get_lang)
            cf_en=false; confirm_skip_enabled && cf_en=true
            cf_bd=false; confirm_is_bound && cf_bd=true
            printf '{"ok":true,"mock":true,"settings":{"lang":"%s"},"confirm":{"skip_enabled":%s,"bound":%s},"carplay":{"installed":true,"autostart":%s,"service_enabled":true,"shim_loaded":%s,"iap2bt_running":%s,"ap_active":%s,"ap_ssid":"IONIQ6-CarPlay","reboot_pending":%s},"ssh":{"running":%s,"port":%d,"binary_present":true,"ip":"%s","cmd":"ssh -p %d sinon@%s"},"wifi":{"has_radio":true,"iface":"wlan0","mode":"%s","connected":%s,"ssid":"%s","bssid":"%s","ipv4":"%s","ipv6_ll":"fe80::292:a5ff:fe5d:5b5e","mac":"00:92:a5:5d:5b:5e","freq_mhz":%d,"channel":%d,"signal_dbm":%d,"signal_bars":%d,"wpa_state":"%s","security":"%s","gateway":"%s","ap_clients":%d,"rx_bytes":1843200,"tx_bytes":4920110},"system":{"uptime_s":%s,"hostname":"%s"}}\n' \
                "$cur_lang" "$cf_en" "$cf_bd" \
                "$cp_auto_b" "$cp_shim_b" "$cp_ap_b" "$cp_ap_b" "$cp_rb_b" \
                "$ssh_b" "$SSH_PORT" "$(jesc "$M_WIFI_IP")" "$SSH_PORT" "$(jesc "$M_WIFI_IP")" \
                "$(jesc "$M_WIFI_MODE")" "$conn" "$(jesc "$M_WIFI_SSID")" "$(jesc "$M_WIFI_BSSID")" \
                "$(jesc "$M_WIFI_IP")" "$M_WIFI_FREQ" "$ch" "$M_WIFI_SIG" "$bars" \
                "$([ "$conn" = "true" ] && echo COMPLETED || echo DISCONNECTED)" \
                "$(jesc "$M_WIFI_SEC")" "$(jesc "$M_WIFI_GW")" \
                "$([ "$M_WIFI_MODE" = "ap" ] && echo 1 || echo 0)" \
                "$up" "$(jesc "$hn")"
            ;;
        carplay_enable|carplay_live_on)
            M_CP_AUTO=1
            M_CP_AP=1
            M_WIFI_MODE=ap
            M_WIFI_SSID="IONIQ6-CarPlay"
            M_WIFI_BSSID="00:92:a5:5d:5b:5e"
            M_WIFI_IP="192.168.68.150"
            M_WIFI_GW="192.168.68.1"
            M_WIFI_FREQ=5745
            M_WIFI_SIG=-42
            M_WIFI_SEC="WPA2-PSK"
            mock_save
            printf '{"ok":true,"reboot_required":false,"message":"CarPlay Wireless attivo LIVE (nessun riavvio richiesto!)."}\n'
            ;;
        carplay_disable|carplay_live_off)
            M_CP_AP=0
            if [ "$M_WIFI_MODE" = "ap" ]; then
                M_WIFI_MODE=disconnected
                M_WIFI_SSID=""
                M_WIFI_IP=""
                M_WIFI_GW=""
                M_WIFI_FREQ=0
                M_WIFI_SIG=0
                M_WIFI_SEC=""
            fi
            mock_save
            printf '{"ok":true,"reboot_required":false,"message":"CarPlay AP in pausa (nessun riavvio). wlan0 libero per Wi-Fi!"}\n'
            ;;
        carplay_autostart_on)
            M_CP_AUTO=1
            mock_save
            printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: ATTIVO."}\n'
            ;;
        carplay_autostart_off)
            M_CP_AUTO=0
            mock_save
            printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: DISATTIVO."}\n'
            ;;
        ssh_enable)
            M_SSH=1
            mock_save
            printf '{"ok":true,"running":true,"port":%d,"ip":"%s","message":"Dropbear SSH attivo sulla porta %d (nessun riavvio)."}\n' \
                "$SSH_PORT" "$(jesc "$M_WIFI_IP")" "$SSH_PORT"
            ;;
        ssh_disable)
            M_SSH=0
            mock_save
            printf '{"ok":true,"running":false,"port":%d,"message":"Dropbear SSH disattivato."}\n' "$SSH_PORT"
            ;;
        wifi_scan)
            if [ "$M_WIFI_MODE" = "ap" ]; then
                printf '{"ok":true,"ap_active":true,"message":"wlan0 e in modalita CarPlay AP. Metti in pausa AP per cercare reti Wi-Fi.","networks":[]}\n'
                return
            fi
            s1=false; saved_has "Casa_5G" && s1=true
            s2=false; saved_has "iPhone di Ian" && s2=true
            s3=false; saved_has "Garage_WiFi" && s3=true
            printf '{"ok":true,"ap_active":false,"networks":['
            printf '{"ssid":"Casa_5G","bssid":"aa:bb:cc:11:22:33","freq_mhz":5180,"channel":36,"signal_dbm":-48,"signal_bars":4,"security":"WPA2","saved":%s},' "$s1"
            printf '{"ssid":"iPhone di Ian","bssid":"aa:bb:cc:44:55:66","freq_mhz":5220,"channel":44,"signal_dbm":-56,"signal_bars":3,"security":"WPA2/WPA3","saved":%s},' "$s2"
            printf '{"ssid":"Garage_WiFi","bssid":"aa:bb:cc:77:88:99","freq_mhz":2437,"channel":6,"signal_dbm":-68,"signal_bars":2,"security":"WPA2","saved":%s},' "$s3"
            printf '{"ssid":"Guest_Open","bssid":"aa:bb:cc:aa:bb:cc","freq_mhz":2412,"channel":1,"signal_dbm":-81,"signal_bars":1,"security":"OPEN","saved":false}'
            printf ']}\n'
            ;;
        wifi_saved)
            emit_saved_json
            ;;
        wifi_connect)
            ssid=${IQ_SSID:-}
            psk=${IQ_PSK:-}
            if [ -z "$ssid" ]; then
                printf '{"ok":false,"error":"empty_ssid","message":"Inserisci il nome della rete (SSID)."}\n'
                return
            fi
            M_CP_AP=0
            M_WIFI_MODE=client
            M_WIFI_SSID="$ssid"
            M_WIFI_BSSID="aa:bb:cc:11:22:33"
            M_WIFI_IP="192.168.1.142"
            M_WIFI_GW="192.168.1.1"
            M_WIFI_FREQ=5180
            M_WIFI_SIG=-49
            M_WIFI_SEC="$( [ -n "$psk" ] && echo WPA2-PSK || echo OPEN )"
            saved_put "$ssid" "$psk" "$M_WIFI_SEC"
            mock_save
            printf '{"ok":true,"ssid":"%s","ipv4":"%s","message":"Connesso a %s (%s)."}\n' \
                "$(jesc "$ssid")" "$M_WIFI_IP" "$(jesc "$ssid")" "$M_WIFI_IP"
            ;;
        wifi_disconnect)
            M_WIFI_MODE=disconnected
            M_WIFI_SSID=""
            M_WIFI_IP=""
            M_WIFI_GW=""
            M_WIFI_FREQ=0
            M_WIFI_SIG=0
            M_WIFI_SEC=""
            mock_save
            printf '{"ok":true,"message":"Wi-Fi disconnesso."}\n'
            ;;
        wifi_forget)
            saved_del "${IQ_SSID:-}"
            printf '{"ok":true,"message":"Rete rimossa dalle reti salvate."}\n'
            ;;
        system_reboot)
            printf '{"ok":true,"message":"[VM Mock] Riavvio simulato (nessun reboot reale in mock mode)."}\n'
            ;;
        set_lang)
            cmd_set_lang
            ;;
        confirm_enable)
            cmd_confirm_enable
            ;;
        confirm_disable)
            cmd_confirm_disable
            ;;
        *)
            printf '{"ok":false,"error":"unknown_action"}\n'
            ;;
    esac
}

if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
    run_mock
    exit 0
fi

# ============================================================================
# REAL HEAD UNIT IMPLEMENTATION (Gen5W_L 260128)
# ============================================================================

find_dropbear() {
    for p in "$LAN_DIR/dropbearmulti" "$BASE/bin/dropbearmulti" /usr/sbin/dropbearmulti /usr/sbin/dropbear; do
        [ -x "$p" ] && { echo "$p"; return 0; }
    done
    return 1
}

ssh_is_running() {
    if grep -qE '^ *[0-9]+: [0-9A-F]{8}:08AE .* 0A ' /proc/net/tcp 2>/dev/null; then
        return 0
    fi
    if grep -qE '^ *[0-9]+: [0-9A-F]{32}:08AE .* 0A ' /proc/net/tcp6 2>/dev/null; then
        return 0
    fi
    if [ -f "$LAN_DIR/db.pid" ]; then
        _dp=$(cat "$LAN_DIR/db.pid" 2>/dev/null || echo "")
        [ -n "$_dp" ] && kill -0 "$_dp" 2>/dev/null && return 0
    fi
    return 1
}

shim_is_loaded() {
    grep -q '/app/lib/libCarPlayAppFramework.so' /proc/mounts 2>/dev/null
}

ap_wpa_pids() {
    for p in $(pidof wpa_supplicant 2>/dev/null); do
        _cmd=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null || echo "")
        [ -n "$_cmd" ] || continue
        case " $_cmd " in
            *" -u "*|*" -e /rw_data/wifi"*|*"/tmp/wpa.conf"*|*"/tmp/wpa_scan.conf"*) ;;
            *) echo "$p" ;;
        esac
    done
}

sta_wpa_pids() {
    for p in $(pidof wpa_supplicant 2>/dev/null); do
        _cmd=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null || echo "")
        [ -n "$_cmd" ] || continue
        case " $_cmd " in
            *" -u "*|*" -e /rw_data/wifi"*|*"/tmp/wpa.conf"*|*"/tmp/wpa_scan.conf"*) echo "$p" ;;
        esac
    done
}

# True ONLY when an AP wpa_supplicant is actually running (bcmdhd leaves stale 'type AP' after kill!)
ap_is_actually_running() {
    [ -n "$(ap_wpa_pids)" ]
}

# Switch bcmdhd wlan0 cleanly from stale AP mode back to managed (station) mode so scan & connect work!
ensure_managed_mode() {
    W=$1
    [ -n "$W" ] || return 1
    cur_type=$(iw dev "$W" info 2>/dev/null | awk '/type/{print $2; exit}')
    if [ -n "$cur_type" ] && [ "$cur_type" != "managed" ]; then
        log "switching $W from $cur_type to managed mode"
        ip link set "$W" down 2>/dev/null || true
        iw dev "$W" set type managed 2>> "$LOG_FILE" || true
        ip link set "$W" up 2>/dev/null || true
        sleep 1
    else
        ip link set "$W" up 2>/dev/null || true
    fi
}

# Stop live CarPlay AP + ap_keeper + iap2bt + dhcpd + dltkeeper + sniff WITHOUT touching libcpaac.so or /tmp/vbtd!
stop_carplay_ap_live() {
    log "stopping live CarPlay AP, ap_keeper, dhcpd, iap2bt"
    for pf in "$IAP2_RUN/apkeeper.pid" "$IAP2_RUN/bootrun.pid" "$IAP2_RUN/dhcpd.pid" "$IAP2_RUN/pid" "$IAP2_RUN/wpa5.pid" "$IAP2_RUN/chanmon.pid" "$IAP2_RUN/dltkeeper.pid" "$IAP2_RUN/sniff.pid"; do
        if [ -f "$pf" ]; then
            p=$(cat "$pf" 2>/dev/null)
            [ -n "$p" ] && kill "$p" 2>/dev/null || true
            rm -f "$pf" 2>/dev/null
        fi
    done
    pkill -f 'iap2_bridge\.sh apkeeper' 2>/dev/null || true
    pkill -f 'iap2_bridge\.sh bootrun' 2>/dev/null || true
    pkill -f 'iap2_bridge\.sh chanmon' 2>/dev/null || true
    pkill -f 'iap2_bridge\.sh dltkeeper' 2>/dev/null || true
    pkill -x iap2bt 2>/dev/null || killall iap2bt 2>/dev/null || true
    killall udhcpd dnsmasq 2>/dev/null || true
    _ap_p=$(ap_wpa_pids)
    if [ -n "$_ap_p" ]; then
        for p in $_ap_p; do kill "$p" 2>/dev/null || true; done
        sleep 1
        for p in $(ap_wpa_pids); do kill -9 "$p" 2>/dev/null || true; done
    fi
    rm -f /var/run/wpa_supplicant/wlan0 /tmp/wpa_ap_ctrl/wlan0 2>/dev/null || true
    W=$(first_wl)
    if [ -n "$W" ]; then
        ip -4 addr flush dev "$W" 2>/dev/null || true
        ensure_managed_mode "$W"
    fi
}

# Race-free Wi-Fi operation lock (atomic mkdir first, only reap provably dead/stale locks)
acquire_wifi_lock() {
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        echo "$$" > "$LOCK_DIR/pid" 2>/dev/null || true
        return 0
    fi
    # Give a just-created lock 1s to write its pid file before checking liveness
    sleep 1
    lpid=$(cat "$LOCK_DIR/pid" 2>/dev/null || echo "")
    if [ -n "$lpid" ] && kill -0 "$lpid" 2>/dev/null; then
        return 1
    fi
    # Only reap if pid is dead OR lock dir has no pid for >60s
    if [ -n "$lpid" ] || [ -n "$(find "$LOCK_DIR" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then
        rm -rf "$LOCK_DIR" 2>/dev/null || true
        if mkdir "$LOCK_DIR" 2>/dev/null; then
            echo "$$" > "$LOCK_DIR/pid" 2>/dev/null || true
            return 0
        fi
    fi
    return 1
}

release_wifi_lock() {
    _cur=$(cat "$LOCK_DIR/pid" 2>/dev/null || echo "")
    [ "$_cur" = "$$" ] && rm -rf "$LOCK_DIR" 2>/dev/null || true
}

ensure_firewall_wlan() {
    W=$1
    if command -v iptables >/dev/null 2>&1; then
        iptables -C INPUT -i "$W" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -i "$W" -j ACCEPT 2>/dev/null || true
        iptables -C OUTPUT -o "$W" -j ACCEPT 2>/dev/null || iptables -I OUTPUT 1 -o "$W" -j ACCEPT 2>/dev/null || true
    fi
}

cmd_status() {
    W=$(first_wl)
    has_radio=false
    [ -n "$W" ] && has_radio=true

    cp_installed=false; [ -x /rw_data/om/iap2/iap2_bridge.sh ] && cp_installed=true
    cp_autostart=false; [ -f /rw_data/om/iap2/autostart ] && cp_autostart=true
    cp_svc=false
    systemctl is-enabled om-iap2-boot.service >/dev/null 2>&1 && cp_svc=true
    cp_shim=false; shim_is_loaded && cp_shim=true
    cp_iap2bt=false; pidof iap2bt >/dev/null 2>&1 && cp_iap2bt=true

    ap_ssid="IONIQ6-CarPlay"
    if [ -f /rw_data/om/iap2/AP.txt ]; then
        _s=$(sed -n 's/^ssid=//p' /rw_data/om/iap2/AP.txt 2>/dev/null | tr -d '\r' | sed -n '1p')
        [ -n "$_s" ] && ap_ssid="$_s"
    fi

    wifi_mode="no_radio"
    wifi_conn=false
    wifi_ssid=""
    wifi_bssid=""
    wifi_ip=""
    wifi_ip6=""
    wifi_mac=""
    wifi_freq=0
    wifi_chan=0
    wifi_sig=0
    wifi_bars=0
    wifi_state="UNAVAILABLE"
    wifi_sec=""
    wifi_gw=""
    wifi_rx=0
    wifi_tx=0
    ap_clients=0
    ap_active=false

    if [ "$has_radio" = "true" ]; then
        wifi_mode="disconnected"
        wifi_state="DISCONNECTED"
        wifi_mac=$(cat "/sys/class/net/$W/address" 2>/dev/null || echo "")
        wifi_rx=$(cat "/sys/class/net/$W/statistics/rx_bytes" 2>/dev/null || echo 0)
        wifi_tx=$(cat "/sys/class/net/$W/statistics/tx_bytes" 2>/dev/null || echo 0)
        wifi_ip=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
        wifi_ip6=$(ip -o -6 addr show dev "$W" scope link 2>/dev/null | sed -n 's/.*inet6 \([0-9a-f:]*\)\/.*/\1/p' | sed -n '1p')
        wifi_gw=$(ip route show dev "$W" 2>/dev/null | awk '$1=="default"{print $3; exit}')

        # Only query control sockets belonging to live wpa_supplicant processes
        wstat=""
        for cdir in "$WPA_CTRL" /var/run/wpa_supplicant /tmp/wpa_ap_ctrl; do
            if [ -e "$cdir/$W" ]; then
                wstat=$(wpa_cli -p "$cdir" -i "$W" status 2>/dev/null)
                [ -n "$wstat" ] && break
            fi
        done

        if [ -n "$wstat" ]; then
            ws=$(printf '%s\n' "$wstat" | sed -n 's/^wpa_state=//p' | sed -n '1p')
            wm=$(printf '%s\n' "$wstat" | sed -n 's/^mode=//p' | sed -n '1p')
            wd=$(printf '%s\n' "$wstat" | sed -n 's/^ssid=//p' | sed -n '1p')
            wb=$(printf '%s\n' "$wstat" | sed -n 's/^bssid=//p' | sed -n '1p')
            wf=$(printf '%s\n' "$wstat" | sed -n 's/^freq=//p' | sed -n '1p')
            wk=$(printf '%s\n' "$wstat" | sed -n 's/^key_mgmt=//p' | sed -n '1p')
            [ -n "$ws" ] && wifi_state="$ws"
            [ -n "$wd" ] && wifi_ssid="$wd"
            [ -n "$wb" ] && wifi_bssid="$wb"
            [ -n "$wf" ] && wifi_freq="$wf"
            [ -n "$wk" ] && wifi_sec="$wk"
            if [ "$wm" = "AP" ] || [ "$wm" = "P2P GO" ]; then
                if ap_is_actually_running; then
                    wifi_mode="ap"
                    ap_active=true
                    wifi_conn=true
                    [ -n "$wifi_ssid" ] && ap_ssid="$wifi_ssid"
                fi
            elif [ "$ws" = "COMPLETED" ]; then
                wifi_mode="client"
                wifi_conn=true
            fi
        fi

        # Enrich with iw dev link / info (NEVER treat stale bcmdhd 'type AP' as active unless AP pid is alive!)
        if command -v iw >/dev/null 2>&1; then
            if ap_is_actually_running; then
                wifi_mode="ap"
                ap_active=true
                wifi_conn=true
                [ -z "$wifi_ssid" ] && wifi_ssid="$ap_ssid"
                ap_clients=$(iw dev "$W" station dump 2>/dev/null | awk '/^Station /{c++} END{print c+0}')
            fi
            iwlink=$(iw dev "$W" link 2>/dev/null)
            if printf '%s\n' "$iwlink" | grep -q '^Connected to '; then
                wifi_mode="client"
                ap_active=false
                wifi_conn=true
                [ -z "$wifi_ssid" ] && wifi_ssid=$(printf '%s\n' "$iwlink" | sed -n 's/^[[:space:]]*SSID: //p' | sed -n '1p')
                [ -z "$wifi_bssid" ] && wifi_bssid=$(printf '%s\n' "$iwlink" | sed -n 's/^Connected to \([0-9a-f:]*\).*/\1/p' | sed -n '1p')
                _f=$(printf '%s\n' "$iwlink" | sed -n 's/^[[:space:]]*freq: \([0-9]*\).*/\1/p' | sed -n '1p')
                [ -n "$_f" ] && wifi_freq="$_f"
                _sig=$(printf '%s\n' "$iwlink" | sed -n 's/^[[:space:]]*signal: \(-[0-9]*\).*/\1/p' | sed -n '1p')
                [ -n "$_sig" ] && wifi_sig="$_sig"
            fi
        fi

        wifi_chan=$(freq_to_chan "${wifi_freq:-0}")
        if [ "$wifi_sig" != "0" ] && [ -n "$wifi_sig" ]; then
            wifi_bars=$(dbm_to_bars "$wifi_sig")
        elif [ "$wifi_conn" = "true" ]; then
            wifi_bars=4
        fi
    fi

    # Reboot is ONLY needed if user wants CarPlay Wireless ON but libcpaac.so shim wasn't loaded at boot
    cp_reboot_pending=false
    if [ "$cp_autostart" = "true" ] && [ "$cp_shim" = "false" ]; then
        cp_reboot_pending=true
    fi

    ssh_run=false; ssh_is_running && ssh_run=true
    ssh_bin=false; find_dropbear >/dev/null 2>&1 && ssh_bin=true
    ssh_ip="${wifi_ip:-192.168.68.150}"

    up=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)
    hn=$(hostname 2>/dev/null || echo Gen5W)
    cur_lang=$(get_lang)
    cf_en=false; confirm_skip_enabled && cf_en=true
    cf_bd=false; confirm_is_bound && cf_bd=true

    printf '{"ok":true,"mock":false,"settings":{"lang":"%s"},"confirm":{"skip_enabled":%s,"bound":%s},"carplay":{"installed":%s,"autostart":%s,"service_enabled":%s,"shim_loaded":%s,"iap2bt_running":%s,"ap_active":%s,"ap_ssid":"%s","reboot_pending":%s},"ssh":{"running":%s,"port":%d,"binary_present":%s,"ip":"%s","cmd":"ssh -p %d sinon@%s"},"wifi":{"has_radio":%s,"iface":"%s","mode":"%s","connected":%s,"ssid":"%s","bssid":"%s","ipv4":"%s","ipv6_ll":"%s","mac":"%s","freq_mhz":%d,"channel":%d,"signal_dbm":%d,"signal_bars":%d,"wpa_state":"%s","security":"%s","gateway":"%s","ap_clients":%d,"rx_bytes":%s,"tx_bytes":%s},"system":{"uptime_s":%s,"hostname":"%s"}}\n' \
        "$cur_lang" "$cf_en" "$cf_bd" \
        "$cp_installed" "$cp_autostart" "$cp_svc" "$cp_shim" "$cp_iap2bt" "$ap_active" "$(jesc "$ap_ssid")" "$cp_reboot_pending" \
        "$ssh_run" "$SSH_PORT" "$ssh_bin" "$(jesc "$ssh_ip")" "$SSH_PORT" "$(jesc "$ssh_ip")" \
        "$has_radio" "$(jesc "${W:-wlan0}")" "$(jesc "$wifi_mode")" "$wifi_conn" \
        "$(jesc "$wifi_ssid")" "$(jesc "$wifi_bssid")" "$(jesc "$wifi_ip")" "$(jesc "$wifi_ip6")" "$(jesc "$wifi_mac")" \
        "${wifi_freq:-0}" "${wifi_chan:-0}" "${wifi_sig:-0}" "${wifi_bars:-0}" \
        "$(jesc "$wifi_state")" "$(jesc "$wifi_sec")" "$(jesc "$wifi_gw")" "${ap_clients:-0}" \
        "${wifi_rx:-0}" "${wifi_tx:-0}" "${up:-0}" "$(jesc "$hn")"
}

ensure_carplay_service_enabled() {
    if ! systemctl is-enabled om-iap2-boot.service >/dev/null 2>&1; then
        mount -o remount,rw / 2>/dev/null || true
        systemctl enable om-iap2-boot.service >/dev/null 2>&1 || true
        sync 2>/dev/null || true
        mount -o remount,ro / 2>/dev/null || true
    fi
}

ensure_iap2_fifos() {
    mkdir -p "$IAP2_RUN" 2>/dev/null || true
    chmod 777 "$IAP2_RUN" 2>/dev/null || true
    chsmack -a '*' "$IAP2_RUN" 2>/dev/null || true
    for f in rx tx cpnp.down cptun.up cptun.down; do
        [ -p "$IAP2_RUN/$f" ] || mkfifo "$IAP2_RUN/$f" 2>/dev/null || true
        chmod 666 "$IAP2_RUN/$f" 2>/dev/null || true
        chsmack -a '*' "$IAP2_RUN/$f" 2>/dev/null || true
    done
}

# Start CarPlay Wireless LIVE (zero reboot if libcpaac.so shim is already bound at boot!)
cmd_carplay_live_on() {
    if [ ! -x /rw_data/om/iap2/iap2_bridge.sh ]; then
        printf '{"ok":false,"error":"not_installed","message":"Bundle ioniq6-carplay non trovato in /rw_data/om/iap2."}\n'
        return
    fi

    # Keep autostart armed so next boot also loads libcpaac.so cleanly
    mkdir -p /rw_data/om/iap2 2>/dev/null
    printf '1\n' > /rw_data/om/iap2/autostart
    echo 0 > /rw_data/om/iap2/boot.trial
    chsmack -a '*' /rw_data/om/iap2/autostart /rw_data/om/iap2/boot.trial 2>/dev/null || true
    ensure_carplay_service_enabled

    # Stop any existing CarPlay stack + client Wi-Fi so we never spawn duplicate racing stacks
    stop_carplay_ap_live
    W=$(first_wl)
    _sta_p=$(sta_wpa_pids)
    if [ -n "$_sta_p" ]; then
        for p in $_sta_p; do kill "$p" 2>/dev/null || true; done
        sleep 1
        for p in $(sta_wpa_pids); do kill -9 "$p" 2>/dev/null || true; done
    fi
    [ -n "$W" ] && rm -f "$WPA_CTRL/$W" /var/run/wpa_supplicant/"$W" 2>/dev/null || true
    [ -n "$W" ] && ip -4 addr flush dev "$W" 2>/dev/null || true

    # Ensure /run/iap2bt + FIFOs exist even if unit booted with CarPlay autostart OFF
    ensure_iap2_fifos

    log "carplay_live_on: launching iap2_bridge.sh bootrun (shim_loaded=$(shim_is_loaded && echo 1 || echo 0))"
    if command -v setsid >/dev/null 2>&1; then
        setsid /bin/sh /rw_data/om/iap2/iap2_bridge.sh bootrun </dev/null >> "$LOG_FILE" 2>&1 &
    else
        nohup /bin/sh /rw_data/om/iap2/iap2_bridge.sh bootrun </dev/null >> "$LOG_FILE" 2>&1 &
    fi
    br_pid=$!
    echo "$br_pid" > "$IAP2_RUN/bootrun.pid" 2>/dev/null || true

    # Wait up to 8s for AP to come up
    i=0
    ap_up=0
    while [ $i -lt 8 ]; do
        if ap_is_actually_running; then ap_up=1; break; fi
        sleep 1
        i=$((i + 1))
    done

    if [ "$ap_up" != "1" ] && ! kill -0 "$br_pid" 2>/dev/null; then
        log "carplay_live_on: AP failed to start"
        printf '{"ok":false,"error":"ap_start_failed","message":"Impossibile avviare AP CarPlay. Controlla /tmp/ioniqapp.log."}\n'
        return
    fi

    if shim_is_loaded; then
        printf '{"ok":true,"reboot_required":false,"message":"CarPlay Wireless riavviato LIVE (audio AAC pronto, nessun riavvio!)."}\n'
    else
        printf '{"ok":true,"reboot_required":true,"message":"AP CarPlay avviato. Per audio AAC wireless riavvia una volta (auto avviata senza shim)."}\n'
    fi
}

cmd_carplay_live_off() {
    stop_carplay_ap_live
    log "carplay_live_off: AP paused, wlan0 ready for Wi-Fi client"
    printf '{"ok":true,"reboot_required":false,"message":"CarPlay Wireless in pausa (nessun riavvio). wlan0 libero per Wi-Fi!"}\n'
}

cmd_carplay_autostart_on() {
    if [ ! -x /rw_data/om/iap2/iap2_bridge.sh ]; then
        printf '{"ok":false,"error":"not_installed","message":"Bundle ioniq6-carplay non installato."}\n'
        return
    fi
    mkdir -p /rw_data/om/iap2 2>/dev/null
    printf '1\n' > /rw_data/om/iap2/autostart
    echo 0 > /rw_data/om/iap2/boot.trial
    chsmack -a '*' /rw_data/om/iap2/autostart /rw_data/om/iap2/boot.trial 2>/dev/null || true
    ensure_carplay_service_enabled
    sync 2>/dev/null || true
    printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: ATTIVO."}\n'
}

cmd_carplay_autostart_off() {
    rm -f /rw_data/om/iap2/autostart 2>/dev/null
    sync 2>/dev/null || true
    printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: DISATTIVO."}\n'
}

cmd_ssh_enable() {
    DB=$(find_dropbear)
    if [ -z "$DB" ]; then
        printf '{"ok":false,"error":"no_dropbear","message":"dropbearmulti non trovato in /rw_data/lan o /rw_data/ioniqapp/bin."}\n'
        return
    fi

    mkdir -p "$LAN_DIR" "$SINON_HOME/.ssh" 2>/dev/null
    for ak in "$LAN_DIR/authorized_keys" "$BASE/authorized_keys" /etc/dropbear/authorized_keys; do
        if [ -s "$ak" ] && [ ! -s "$SINON_HOME/.ssh/authorized_keys" ]; then
            cp "$ak" "$SINON_HOME/.ssh/authorized_keys" 2>/dev/null
            break
        fi
    done
    chmod 700 "$SINON_HOME" "$SINON_HOME/.ssh" 2>/dev/null || true
    [ -f "$SINON_HOME/.ssh/authorized_keys" ] && chmod 600 "$SINON_HOME/.ssh/authorized_keys" 2>/dev/null || true

    if [ -L /tmp/shadow ]; then
        t=$(readlink /tmp/shadow 2>/dev/null)
        [ -n "$t" ] && [ -f "$t" ] && cp "$t" /tmp/.sh 2>/dev/null && chmod 600 /tmp/.sh && mv -f /tmp/.sh /tmp/shadow
    fi
    [ -f /tmp/passwd ] || : > /tmp/passwd
    [ -f /tmp/shadow ] || : > /tmp/shadow
    [ -f /tmp/shells ] || : > /tmp/shells
    grep -qx /bin/sh /tmp/shells 2>/dev/null || echo /bin/sh >> /tmp/shells
    grep -q '^sinon:' /tmp/passwd 2>/dev/null || echo 'sinon:x:0:0:SINON:/tmp/sinon-home:/bin/sh' >> /tmp/passwd
    grep -q '^sinon:' /tmp/shadow 2>/dev/null || echo 'sinon:!:19000:0:99999:7:::' >> /tmp/shadow

    HK="$LAN_DIR/host_key"
    if [ ! -s "$HK" ]; then
        rm -f "$HK" 2>/dev/null || true
        case "$DB" in
            *dropbearmulti)
                "$DB" dropbearkey -t ed25519 -f "$HK" >> "$LOG_FILE" 2>&1 || \
                { rm -f "$HK" 2>/dev/null || true; "$DB" dropbearkey -t rsa -f "$HK" >> "$LOG_FILE" 2>&1 || true; }
                ;;
            *)
                dropbearkey -t ed25519 -f "$HK" >> "$LOG_FILE" 2>&1 || \
                { rm -f "$HK" 2>/dev/null || true; dropbearkey -t rsa -f "$HK" >> "$LOG_FILE" 2>&1 || true; }
                ;;
        esac
    fi

    W=$(first_wl)
    if command -v iptables >/dev/null 2>&1; then
        [ -n "$W" ] && ensure_firewall_wlan "$W"
        iptables -C INPUT -p tcp --dport "$SSH_PORT" -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport "$SSH_PORT" -j ACCEPT 2>/dev/null || true
        iptables -C OUTPUT -p tcp --sport "$SSH_PORT" -j ACCEPT 2>/dev/null || iptables -I OUTPUT 1 -p tcp --sport "$SSH_PORT" -j ACCEPT 2>/dev/null || true
    fi

    # Stop only previous listener (preserve active SSH sessions if possible)
    if [ -f "$LAN_DIR/db.pid" ]; then
        _old_db=$(cat "$LAN_DIR/db.pid" 2>/dev/null || echo "")
        [ -n "$_old_db" ] && kill "$_old_db" 2>/dev/null || true
        rm -f "$LAN_DIR/db.pid" 2>/dev/null
        sleep 1
    elif ssh_is_running; then
        pkill -f "dropbear.*:$SSH_PORT" 2>/dev/null || true
        sleep 1
    fi

    case "$DB" in
        *dropbearmulti)
            if command -v setsid >/dev/null 2>&1; then
                setsid "$DB" dropbear -e -m -r "$HK" -p "0.0.0.0:$SSH_PORT" -P "$LAN_DIR/db.pid" </dev/null >> "$LOG_FILE" 2>&1 &
            else
                nohup "$DB" dropbear -e -m -r "$HK" -p "0.0.0.0:$SSH_PORT" -P "$LAN_DIR/db.pid" </dev/null >> "$LOG_FILE" 2>&1 &
            fi
            ;;
        *)
            if command -v setsid >/dev/null 2>&1; then
                setsid "$DB" -e -m -r "$HK" -p "0.0.0.0:$SSH_PORT" -P "$LAN_DIR/db.pid" </dev/null >> "$LOG_FILE" 2>&1 &
            else
                nohup "$DB" -e -m -r "$HK" -p "0.0.0.0:$SSH_PORT" -P "$LAN_DIR/db.pid" </dev/null >> "$LOG_FILE" 2>&1 &
            fi
            ;;
    esac

    sleep 1
    ip4=""
    [ -n "$W" ] && ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
    if ssh_is_running; then
        log "ssh_enable: listening on 0.0.0.0:$SSH_PORT (ip=$ip4)"
        printf '{"ok":true,"running":true,"port":%d,"ip":"%s","message":"SSH attivo su porta %d (nessun riavvio richiesto)."}\n' \
            "$SSH_PORT" "$(jesc "$ip4")" "$SSH_PORT"
    else
        log "ssh_enable: failed to start dropbear"
        printf '{"ok":false,"running":false,"error":"start_failed","message":"Impossibile avviare dropbear. Controlla /tmp/ioniqapp.log."}\n'
    fi
}

cmd_ssh_disable() {
    if [ -f "$LAN_DIR/db.pid" ]; then
        kill "$(cat "$LAN_DIR/db.pid" 2>/dev/null)" 2>/dev/null || true
        rm -f "$LAN_DIR/db.pid" 2>/dev/null
    fi
    pkill -f 'dropbearmulti dropbear' 2>/dev/null || true
    pkill -x dropbear 2>/dev/null || true
    sleep 1
    log "ssh_disable: stopped"
    printf '{"ok":true,"running":false,"port":%d,"message":"SSH disattivato."}\n' "$SSH_PORT"
}

parse_iw_scan() {
    # Note: BusyBox 1.24 awk crashes with SIGABRT on `getline < var` (frees argv stack ptr).
    # Feed saved SSIDs inline as __IQ_SAVED__\t<ssid> lines so awk opens ZERO files!
    awk '
        BEGIN {
            bssid=""; ssid=""; freq=0; sig=-99; sec="OPEN"
        }
        /^__IQ_SAVED__\t/ {
            split($0, a, "\t")
            if (a[2] != "") saved[a[2]] = 1
            next
        }
        function flush_bss() {
            if (ssid != "" && ssid !~ /^\\x00/) {
                if (!(ssid in best_sig) || sig > best_sig[ssid]) {
                    best_sig[ssid] = sig
                    best_bssid[ssid] = bssid
                    best_freq[ssid] = freq
                    best_sec[ssid] = sec
                }
            }
        }
        /^BSS / {
            flush_bss()
            bssid = $2; sub(/\(.*/, "", bssid)
            ssid=""; freq=0; sig=-99; sec="OPEN"
            next
        }
        /^[[:space:]]*freq:/ { freq = int($2); next }
        /^[[:space:]]*signal:/ { sig = int($2); next }
        /^[[:space:]]*SSID:/ {
            s = $0; sub(/^[[:space:]]*SSID: ?/, "", s)
            ssid = s
            next
        }
        /RSN:/ { if (sec == "OPEN" || sec == "WEP" || sec == "WPA") sec = "WPA2"; next }
        /SAE/ { sec = "WPA3"; next }
        /WPA:/ { if (sec == "OPEN" || sec == "WEP") sec = "WPA"; next }
        /Privacy/ { if (sec == "OPEN") sec = "WEP"; next }
        END {
            flush_bss()
            n = 0
            for (s in best_sig) { n++; idx[n] = s }
            for (i = 2; i <= n; i++) {
                k = idx[i]; j = i - 1
                while (j >= 1 && best_sig[idx[j]] < best_sig[k]) {
                    idx[j+1] = idx[j]; j--
                }
                idx[j+1] = k
            }
            printf "{\"ok\":true,\"ap_active\":false,\"networks\":["
            for (i = 1; i <= n; i++) {
                s = idx[i]; sig = best_sig[s]; freq = best_freq[s]
                chan = (freq >= 2412 && freq <= 2472) ? int((freq - 2407)/5) : (freq >= 5180 ? int((freq - 5000)/5) : 0)
                bars = (sig >= -55) ? 4 : (sig >= -67 ? 3 : (sig >= -78 ? 2 : (sig >= -88 ? 1 : 0)))
                es = s; gsub(/\\/, "\\\\", es); gsub(/"/, "\\\"", es)
                if (i > 1) printf ","
                printf "{\"ssid\":\"%s\",\"bssid\":\"%s\",\"freq_mhz\":%d,\"channel\":%d,\"signal_dbm\":%d,\"signal_bars\":%d,\"security\":\"%s\",\"saved\":%s}",
                    es, best_bssid[s], freq, chan, sig, bars, best_sec[s], (s in saved ? "true" : "false")
            }
            printf "]}\n"
        }
    '
}

parse_wpa_scan() {
    awk -F '\t' '
        /^__IQ_SAVED__\t/ {
            if ($2 != "") saved[$2] = 1
            next
        }
        /^bssid \/ / { next }
        {
            bssid=$1; freq=int($2); sig=int($3); flags=$4; ssid=$5
            if (ssid == "" || ssid ~ /^\\x00/) next
            sec = "OPEN"
            if (flags ~ /SAE/) sec = "WPA3"
            else if (flags ~ /WPA2|RSN/) sec = "WPA2"
            else if (flags ~ /WPA/) sec = "WPA"
            else if (flags ~ /WEP/) sec = "WEP"
            if (!(ssid in best_sig) || sig > best_sig[ssid]) {
                best_sig[ssid] = sig
                best_bssid[ssid] = bssid
                best_freq[ssid] = freq
                best_sec[ssid] = sec
            }
        }
        END {
            n = 0
            for (s in best_sig) { n++; idx[n] = s }
            for (i = 2; i <= n; i++) {
                k = idx[i]; j = i - 1
                while (j >= 1 && best_sig[idx[j]] < best_sig[k]) {
                    idx[j+1] = idx[j]; j--
                }
                idx[j+1] = k
            }
            printf "{\"ok\":true,\"ap_active\":false,\"networks\":["
            for (i = 1; i <= n; i++) {
                s = idx[i]; sig = best_sig[s]; freq = best_freq[s]
                chan = (freq >= 2412 && freq <= 2472) ? int((freq - 2407)/5) : (freq >= 5180 ? int((freq - 5000)/5) : 0)
                bars = (sig >= -55) ? 4 : (sig >= -67 ? 3 : (sig >= -78 ? 2 : (sig >= -88 ? 1 : 0)))
                es = s; gsub(/\\/, "\\\\", es); gsub(/"/, "\\\"", es)
                if (i > 1) printf ","
                printf "{\"ssid\":\"%s\",\"bssid\":\"%s\",\"freq_mhz\":%d,\"channel\":%d,\"signal_dbm\":%d,\"signal_bars\":%d,\"security\":\"%s\",\"saved\":%s}",
                    es, best_bssid[s], freq, chan, sig, bars, best_sec[s], (s in saved ? "true" : "false")
            }
            printf "]}\n"
        }
    '
}

emit_saved_prefix() {
    if [ -f "$SAVED_FILE" ]; then
        awk -F '\t' '$1 != "" { printf "__IQ_SAVED__\t%s\n", $1 }' "$SAVED_FILE" 2>/dev/null || true
    fi
}

cmd_wifi_scan() {
    W=$(first_wl)
    if [ -z "$W" ]; then
        modprobe cfg80211 2>/dev/null || true
        modprobe bcmdhd 2>/dev/null || true
        sleep 1
        W=$(first_wl)
    fi
    if [ -z "$W" ]; then
        printf '{"ok":false,"error":"no_radio","ap_active":false,"message":"Nessuna scheda Wi-Fi rilevata su questa unita.","networks":[]}\n'
        return
    fi

    # Only report AP-blocked if an AP wpa_supplicant is ACTUALLY running (ignore stale bcmdhd type AP)
    if ap_is_actually_running; then
        printf '{"ok":true,"ap_active":true,"message":"wlan0 e occupato da CarPlay AP. Premi Spegni AP per cercare reti Wi-Fi.","networks":[]}\n'
        return
    fi

    if ! acquire_wifi_lock; then
        printf '{"ok":false,"error":"busy","ap_active":false,"message":"Operazione Wi-Fi gia in corso. Attendi...","networks":[]}\n'
        return
    fi
    started_tmp=0
    trap 'if [ "$started_tmp" = "1" ]; then pkill -f "/tmp/wpa_scan.conf" 2>/dev/null || true; rm -f "$WPA_CTRL/$W" 2>/dev/null || true; fi; release_wifi_lock' EXIT INT TERM

    # Keep OEM supplicantmanager out of the way and force bcmdhd into managed mode
    systemctl mask --runtime supplicantmanager.path supplicantmanager.service >/dev/null 2>&1 || true
    ensure_managed_mode "$W"

    # Attempt 1: iw dev wlan0 scan (with one retry on -EBUSY)
    raw=$(iw dev "$W" scan 2>> "$LOG_FILE")
    if [ -z "$raw" ] || ! printf '%s\n' "$raw" | grep -q '^BSS '; then
        sleep 1
        raw=$(iw dev "$W" scan 2>> "$LOG_FILE")
    fi

    if printf '%s\n' "$raw" | grep -q '^BSS '; then
        log "wifi_scan: iw scan succeeded ($(printf '%s\n' "$raw" | grep -c '^BSS ') BSS)"
        { emit_saved_prefix; printf '%s\n' "$raw"; } | parse_iw_scan
        return
    fi

    # Attempt 2: wpa_cli scan (start a temporary station supplicant if none is running — forces bcmdhd STA scan!)
    cdir="$WPA_CTRL"
    if [ -n "$(sta_wpa_pids)" ] && [ -e "$WPA_CTRL/$W" ]; then
        cdir="$WPA_CTRL"
    elif [ -n "$(sta_wpa_pids)" ] && [ -e "/var/run/wpa_supplicant/$W" ]; then
        cdir="/var/run/wpa_supplicant"
    else
        for p in $(sta_wpa_pids); do kill "$p" 2>/dev/null || true; done
        mkdir -p "$WPA_CTRL" 2>/dev/null
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
        printf 'ctrl_interface=%s\nupdate_config=1\n' "$WPA_CTRL" > /tmp/wpa_scan.conf
        wpa_supplicant -B -i "$W" -c /tmp/wpa_scan.conf -D nl80211 >> "$LOG_FILE" 2>&1 || \
        wpa_supplicant -B -i "$W" -c /tmp/wpa_scan.conf -D wext >> "$LOG_FILE" 2>&1 || true
        started_tmp=1
        sleep 1
    fi

    wres=""
    if [ -e "$cdir/$W" ]; then
        wpa_cli -p "$cdir" -i "$W" scan >/dev/null 2>&1 || true
        sleep 3
        wres=$(wpa_cli -p "$cdir" -i "$W" scan_results 2>/dev/null)
    fi

    if [ "$started_tmp" = "1" ]; then
        pkill -f '/tmp/wpa_scan.conf' 2>/dev/null || true
        sleep 1
        pkill -9 -f '/tmp/wpa_scan.conf' 2>/dev/null || true
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
        started_tmp=0
    fi

    lines=$(printf '%s\n' "$wres" | wc -l)
    if [ "$lines" -gt 1 ]; then
        log "wifi_scan: wpa_cli scan succeeded ($((lines - 1)) entries)"
        { emit_saved_prefix; printf '%s\n' "$wres"; } | parse_wpa_scan
        return
    fi

    log "wifi_scan: no networks found (iw + wpa_cli empty, type=$(iw dev "$W" info 2>/dev/null | awk '/type/{print $2}'))"
    printf '{"ok":true,"ap_active":false,"message":"Nessuna rete trovata. Riprova tra 2 secondi o usa + Rete manuale.","networks":[]}\n'
}

cmd_wifi_saved() {
    emit_saved_json
}

cmd_wifi_connect() {
    ssid=${IQ_SSID:-}
    psk=${IQ_PSK:-}
    use_saved=${IQ_USE_SAVED:-0}

    if [ -z "$ssid" ]; then
        printf '{"ok":false,"error":"empty_ssid","message":"Nome rete (SSID) mancante."}\n'
        return
    fi

    if [ "$use_saved" = "1" ] && [ -z "$psk" ]; then
        psk=$(saved_get_psk "$ssid" || echo "")
    fi

    W=$(first_wl)
    if [ -z "$W" ]; then
        modprobe cfg80211 2>/dev/null || true
        modprobe bcmdhd 2>/dev/null || true
        sleep 1
        W=$(first_wl)
    fi
    if [ -z "$W" ]; then
        printf '{"ok":false,"error":"no_radio","message":"Nessuna interfaccia Wi-Fi disponibile."}\n'
        return
    fi

    if ! acquire_wifi_lock; then
        printf '{"ok":false,"error":"busy","message":"Operazione Wi-Fi gia in corso. Attendi..."}\n'
        return
    fi
    trap 'release_wifi_lock' EXIT INT TERM

    log "wifi_connect: ssid=[$ssid] psk_len=${#psk}"

    # Free wlan0 cleanly from CarPlay AP, ap_keeper, and OEM supplicantmanager (zero reboot!)
    stop_carplay_ap_live
    systemctl mask --runtime supplicantmanager.path supplicantmanager.service >/dev/null 2>&1 || true
    if pidof wpa_supplicant >/dev/null 2>&1; then
        pkill -f wpa_supplicant 2>/dev/null || true
        sleep 1
        pkill -9 -f wpa_supplicant 2>/dev/null || true
    fi
    rm -f "$WPA_CTRL/$W" /var/run/wpa_supplicant/"$W" /tmp/wpa_ap_ctrl/"$W" 2>/dev/null || true
    ensure_managed_mode "$W"

    ensure_firewall_wlan "$W"
    ip -4 addr flush dev "$W" 2>/dev/null || true
    ip link set "$W" up 2>/dev/null || true
    mkdir -p "$WPA_CTRL" 2>/dev/null

    # Encode SSID as hex (immune to \, ", spaces, UTF-8 in wpa_supplicant v2.5)
    ssid_hex=""
    if command -v od >/dev/null 2>&1; then
        ssid_hex=$(printf '%s' "$ssid" | od -An -tx1 2>/dev/null | tr -d ' \t\r\n')
    fi
    if [ -n "$ssid_hex" ]; then
        ssid_line="ssid=$ssid_hex"
    else
        ssid_line="ssid=P\"$(wesc "$ssid")\""
    fi

    if [ -n "$psk" ]; then
        psk_line=""
        # 64-hex raw PSK -> unquoted; 8..63 char passphrase -> wpa_passphrase 64-hex (immune to \, ")
        if [ "${#psk}" -eq 64 ] && printf '%s' "$psk" | grep -qE '^[0-9a-fA-F]{64}$'; then
            psk_line="psk=$psk"
        elif command -v wpa_passphrase >/dev/null 2>&1 && [ "${#psk}" -ge 8 ] && [ "${#psk}" -le 63 ]; then
            psk_hex=$(wpa_passphrase "$ssid" "$psk" 2>/dev/null | sed -n 's/^[[:space:]]*psk=\([0-9a-fA-F]\{64\}\)$/\1/p' | sed -n '1p')
            [ -n "$psk_hex" ] && psk_line="psk=$psk_hex"
        fi
        [ -n "$psk_line" ] || psk_line="psk=\"$psk\""
        cat > /tmp/wpa.conf <<EOF
ctrl_interface=$WPA_CTRL
update_config=1
network={
    $ssid_line
    $psk_line
    scan_ssid=1
}
EOF
        sec="WPA2"
    else
        cat > /tmp/wpa.conf <<EOF
ctrl_interface=$WPA_CTRL
update_config=1
network={
    $ssid_line
    key_mgmt=NONE
    scan_ssid=1
}
EOF
        sec="OPEN"
    fi
    chmod 600 /tmp/wpa.conf 2>/dev/null

    ok=0
    for drv in nl80211 wext; do
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
        wpa_supplicant -B -i "$W" -c /tmp/wpa.conf -D "$drv" >> "$LOG_FILE" 2>&1 || true
        sleep 1
        # Fail fast if wpa_supplicant exited immediately instead of hanging 12s
        if [ ! -e "$WPA_CTRL/$W" ]; then
            log "wifi_connect: wpa_supplicant -D $drv did not create $WPA_CTRL/$W"
            pkill -f "wpa_supplicant.*$W" 2>/dev/null || true
            continue
        fi
        max_wait=12
        [ "$drv" = "wext" ] && max_wait=8
        i=0
        while [ $i -lt $max_wait ]; do
            st=$(wpa_cli -p "$WPA_CTRL" -i "$W" status 2>/dev/null | sed -n 's/^wpa_state=//p')
            [ "$st" = "COMPLETED" ] && { ok=1; break; }
            i=$((i + 1))
            sleep 1
        done
        [ $ok -eq 1 ] && break
        pkill -f "wpa_supplicant.*$W" 2>/dev/null || true
        sleep 1
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
    done

    if [ $ok -ne 1 ]; then
        log "wifi_connect: association failed for [$ssid]"
        printf '{"ok":false,"error":"assoc_failed","message":"Connessione a %s fallita (password errata o segnale assente)."}\n' "$(jesc "$ssid")"
        return
    fi

    ip4=""
    DHCP_SCRIPT="$BASE/bin/udhcpc.script"
    if [ -x "$BASE/bin/busybox" ] && [ -x "$DHCP_SCRIPT" ]; then
        "$BASE/bin/busybox" udhcpc -i "$W" -s "$DHCP_SCRIPT" -n -q -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
    elif command -v udhcpc >/dev/null 2>&1; then
        if [ -x "$DHCP_SCRIPT" ]; then
            udhcpc -i "$W" -s "$DHCP_SCRIPT" -n -q -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        else
            udhcpc -i "$W" -n -q -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        fi
        ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
    fi
    # Safe static fallback for home LAN if DHCP did not respond (mirrors lan.sh)
    if [ -z "$ip4" ] && [ -f "$LAN_DIR/wifi.txt" ]; then
        lan_ssid=$(sed -n 's/^ssid=//p' "$LAN_DIR/wifi.txt" 2>/dev/null | tr -d '\r' | sed -n '1p')
        if [ -n "$lan_ssid" ] && [ "$ssid" = "$lan_ssid" ]; then
            ip -4 addr flush dev "$W" 2>/dev/null || true
            ip addr add 192.168.68.150/24 brd + dev "$W" 2>/dev/null || true
            ip link set "$W" up 2>/dev/null || true
            ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
            log "wifi_connect: static fallback for [$ssid] -> ip=[$ip4]"
        fi
    fi

    saved_put "$ssid" "$psk" "$sec"
    log "wifi_connect: connected to [$ssid] ip=[$ip4]"

    if [ -n "$ip4" ]; then
        printf '{"ok":true,"ssid":"%s","ipv4":"%s","message":"Connesso a %s (IP %s)."}\n' \
            "$(jesc "$ssid")" "$(jesc "$ip4")" "$(jesc "$ssid")" "$(jesc "$ip4")"
    else
        printf '{"ok":true,"ssid":"%s","ipv4":"","message":"Associato a %s, ma nessun IP DHCP ricevuto."}\n' \
            "$(jesc "$ssid")" "$(jesc "$ssid")"
    fi
}

cmd_wifi_disconnect() {
    if ap_is_actually_running; then
        printf '{"ok":false,"error":"ap_active","message":"CarPlay AP e attivo su wlan0. Usa il toggle CarPlay per spegnerlo."}\n'
        return
    fi
    W=$(first_wl)
    _sta_p=$(sta_wpa_pids)
    if [ -n "$_sta_p" ]; then
        for p in $_sta_p; do kill "$p" 2>/dev/null || true; done
        sleep 1
        for p in $(sta_wpa_pids); do kill -9 "$p" 2>/dev/null || true; done
    fi
    [ -n "$W" ] && rm -f "$WPA_CTRL/$W" 2>/dev/null || true
    [ -n "$W" ] && ip -4 addr flush dev "$W" 2>/dev/null || true
    log "wifi_disconnect: done"
    printf '{"ok":true,"message":"Wi-Fi disconnesso."}\n'
}

cmd_wifi_forget() {
    ssid=${IQ_SSID:-}
    saved_del "$ssid"
    printf '{"ok":true,"message":"Rete %s rimossa."}\n' "$(jesc "$ssid")"
}

cmd_system_reboot() {
    log "system_reboot requested from UI"
    if command -v setsid >/dev/null 2>&1; then
        setsid /bin/sh -c 'sync; sleep 1; /sbin/reboot 2>/dev/null || systemctl reboot 2>/dev/null || reboot' </dev/null >/dev/null 2>&1 &
    else
        ( sync; sleep 1; /sbin/reboot 2>/dev/null || systemctl reboot 2>/dev/null || reboot ) </dev/null >/dev/null 2>&1 &
    fi
    printf '{"ok":true,"message":"Riavvio dell unita in corso..."}\n'
}

case "$ACTION" in
    status)                cmd_status ;;
    carplay_enable)        cmd_carplay_live_on ;;
    carplay_disable)       cmd_carplay_live_off ;;
    carplay_live_on)       cmd_carplay_live_on ;;
    carplay_live_off)      cmd_carplay_live_off ;;
    carplay_autostart_on)  cmd_carplay_autostart_on ;;
    carplay_autostart_off) cmd_carplay_autostart_off ;;
    ssh_enable)            cmd_ssh_enable ;;
    ssh_disable)           cmd_ssh_disable ;;
    wifi_scan)             cmd_wifi_scan ;;
    wifi_saved)            cmd_wifi_saved ;;
    wifi_connect)          cmd_wifi_connect ;;
    wifi_disconnect)       cmd_wifi_disconnect ;;
    wifi_forget)           cmd_wifi_forget ;;
    system_reboot)         cmd_system_reboot ;;
    set_lang)              cmd_set_lang ;;
    confirm_enable)        cmd_confirm_enable ;;
    confirm_disable)       cmd_confirm_disable ;;
    *)                     printf '{"ok":false,"error":"unknown_action"}\n' ;;
esac
