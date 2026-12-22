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

# Decode \xHH, \\, \", \t escapes emitted by iw scan / wpa_cli into raw UTF-8 bytes
unescape_ssid() {
    LC_ALL=C awk '
        function hexv(c,    p) {
            p = index("0123456789abcdef", tolower(c))
            return p > 0 ? p - 1 : -1
        }
        function decode(s,    out, i, n, c, h1, h2) {
            out = ""; i = 1; n = length(s)
            while (i <= n) {
                c = substr(s, i, 1)
                if (c == "\\" && i < n) {
                    c2 = substr(s, i + 1, 1)
                    if (c2 == "x" && i + 3 <= n) {
                        h1 = hexv(substr(s, i + 2, 1))
                        h2 = hexv(substr(s, i + 3, 1))
                        if (h1 >= 0 && h2 >= 0) {
                            out = out sprintf("%c", h1 * 16 + h2)
                            i += 4
                            continue
                        }
                    } else if (c2 == "\\") { out = out "\\"; i += 2; continue }
                    else if (c2 == "\"") { out = out "\""; i += 2; continue }
                    else if (c2 == "t") { out = out "\t"; i += 2; continue }
                    else if (c2 == "e") { out = out sprintf("%c", 27); i += 2; continue }
                }
                out = out c
                i++
            }
            return out
        }
        BEGIN { ORS="" }
        {
            if (NR > 1) printf "\n"
            printf "%s", decode($0)
        }
    '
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

saved_get_sec() {
    [ -f "$SAVED_FILE" ] || return 1
    IQ_MATCH="$1" awk -F '\t' '$1 == ENVIRON["IQ_MATCH"] { print $3; exit }' "$SAVED_FILE" 2>/dev/null
}

saved_put() {
    s=$1; p=$2; sec=${3:-WPA2}
    # Reject tabs/newlines that would corrupt tab-delimited TSV storage
    case "$s" in *'	'*|*'
'*) return 1 ;; esac
    case "$p" in *'	'*|*'
'*) return 1 ;; esac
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
    l="en"
    if [ -f "$SETTINGS_FILE" ]; then
        _v=$(sed -n 's/^LANG=//p' "$SETTINGS_FILE" 2>/dev/null | tr -d '\r' | sed -n '1p')
        case "$_v" in en|it|fr) l="$_v" ;; esac
    fi
    echo "$l"
}

cmd_set_lang() {
    l=${IQ_LANG:-en}
    case "$l" in
        en|it|fr) ;;
        *) printf '{"ok":false,"error":"invalid_lang","message":"Unsupported language."}\n'; return ;;
    esac
    mkdir -p "$BASE" 2>/dev/null || true
    printf 'LANG=%s\n' "$l" > "$SETTINGS_FILE"
    chmod 644 "$SETTINGS_FILE" 2>/dev/null || true
    chsmack -a '_' "$SETTINGS_FILE" 2>/dev/null || true
    sync 2>/dev/null || true
    if [ "$l" = "en" ]; then
        printf '{"ok":true,"lang":"en","message":"Language set to English."}\n'
    elif [ "$l" = "fr" ]; then
        printf '{"ok":true,"lang":"fr","message":"Langue réglée sur Français."}\n'
    else
        printf '{"ok":true,"lang":"it","message":"Lingua impostata su Italiano."}\n'
    fi
}

confirm_skip_enabled() {
    [ -f "$BASE/skip_confirm" ]
}

confirm_is_bound() {
    grep -qE ' /app/share/AppStandbyClock/(qml_eco3\.0|new_qml|qml_genesis)/Screen_AppStandbyClock_Confirm_Profile\.qml ' /proc/mounts 2>/dev/null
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
    elif [ "$(get_lang)" = "fr" ]; then
        printf '{"ok":true,"skip_enabled":true,"message":"Confirmation auto activée à chaque démarrage."}\n'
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
    elif [ "$(get_lang)" = "fr" ]; then
        printf '{"ok":true,"skip_enabled":false,"message":"Confirmation auto désactivée (écran d'\''origine rétabli)."}\n'
    else
        printf '{"ok":true,"skip_enabled":false,"message":"Auto-conferma disattivata (schermata originale ripristinata)."}\n'
    fi
}

# ============================================================================
# SHARED TIER 1 + TIER 2 FEATURES (Vehicle, Status Bar, OTA, Star Key, Logs, CAN, USB)
# ============================================================================
BIN_DIR="$BASE/bin"
LOG_DIR="$BASE/logs"
mkdir -p "$LOG_DIR" "$LOG_DIR/can" 2>/dev/null || true

helper_path() {
    if [ -x "$BIN_DIR/$1" ]; then
        echo "$BIN_DIR/$1"
    else
        _self_dir=${0%/*}
        [ -x "$_self_dir/$1" ] && echo "$_self_dir/$1" || echo "$BIN_DIR/$1"
    fi
}

statusbar_enabled() {
    [ ! -f "$BASE/no_statusbar" ]
}

statusbar_is_bound() {
    grep -qE ' /app/share/Statusbar/qml_(eco3\.0|new2\.0|genesis)/main\.qml ' /proc/mounts 2>/dev/null
}

emit_tier12_status_json() {
    _h_pc=$(helper_path ioniq-precond.sh)
    _h_ota=$(helper_path ioniq-ota.sh)
    _h_sk=$(helper_path ioniq-starkey.sh)
    _h_sli=$(helper_path ioniq-sli.sh)
    _h_rc=$(helper_path ioniq-rclimate.sh)
    _h_can=$(helper_path ioniq-canlog.sh)
    _h_bl=$(helper_path ioniq-bootlogo.sh)

    pc_run=false; pc_el=0
    if [ -x "$_h_pc" ]; then
        [ "$(/bin/sh "$_h_pc" state 2>/dev/null)" = "on" ] && pc_run=true
        pc_el=$(/bin/sh "$_h_pc" elapsed 2>/dev/null || echo 0)
        case "$pc_el" in ''|*[!0-9]*) pc_el=0 ;; esac
    fi

    ota_en=false; ota_w=false; ota_cl="unknown"; ota_last="none"
    if [ -x "$_h_ota" ]; then
        [ "$(/bin/sh "$_h_ota" state 2>/dev/null)" = "on" ] && ota_en=true
        [ "$(/bin/sh "$_h_ota" watcher_state 2>/dev/null)" = "running" ] && ota_w=true
        ota_cl=$(/bin/sh "$_h_ota" client_state 2>/dev/null || echo "unknown")
        ota_last=$(/bin/sh "$_h_ota" last_check 2>/dev/null || echo "none")
    fi

    sk_mode="off"; sk_w=false
    if [ -x "$_h_sk" ]; then
        sk_mode=$(/bin/sh "$_h_sk" state 2>/dev/null || echo "off")
        [ "$(/bin/sh "$_h_sk" watcher_state 2>/dev/null)" = "running" ] && sk_w=true
    fi

    sli_mode="off"; sli_w=false; sli_last="none"
    if [ -x "$_h_sli" ]; then
        sli_mode=$(/bin/sh "$_h_sli" state 2>/dev/null || echo "off")
        [ "$(/bin/sh "$_h_sli" watcher_state 2>/dev/null)" = "running" ] && sli_w=true
        sli_last=$(/bin/sh "$_h_sli" last_event 2>/dev/null || echo "none")
    fi

    rc_seats="off"; rc_log=false; rc_w=false
    if [ -x "$_h_rc" ]; then
        rc_seats=$(/bin/sh "$_h_rc" seatstate 2>/dev/null || echo "off")
        [ "$(/bin/sh "$_h_rc" logstate 2>/dev/null)" = "on" ] && rc_log=true
        [ "$(/bin/sh "$_h_rc" watcher_state 2>/dev/null)" = "running" ] && rc_w=true
    fi

    sb_en=false; statusbar_enabled && sb_en=true
    sb_bd=false; statusbar_is_bound && sb_bd=true

    can_run=false; can_file=""; can_lines=0; can_size=0
    if [ -x "$_h_can" ]; then
        [ "$(/bin/sh "$_h_can" state 2>/dev/null)" = "on" ] && can_run=true
        can_file=$(/bin/sh "$_h_can" file 2>/dev/null || echo "")
        can_lines=$(/bin/sh "$_h_can" lines 2>/dev/null || echo 0)
        can_size=$(/bin/sh "$_h_can" size 2>/dev/null || echo 0)
        case "$can_lines" in ''|*[!0-9]*) can_lines=0 ;; esac
        case "$can_size" in ''|*[!0-9]*) can_size=0 ;; esac
    fi

    bl_preset="stock"; bl_mnt=false; bl_cache=0; bl_usb=""
    if [ -x "$_h_bl" ]; then
        bl_preset=$(/bin/sh "$_h_bl" state 2>/dev/null || echo "stock")
        [ "$(/bin/sh "$_h_bl" mounted 2>/dev/null)" = "1" ] && bl_mnt=true
        bl_cache=$(/bin/sh "$_h_bl" cached_size 2>/dev/null || echo 0)
        case "$bl_cache" in ''|*[!0-9]*) bl_cache=0 ;; esac
        bl_usb=$(/bin/sh "$_h_bl" usb_find 2>/dev/null || echo "")
    fi

    printf '"precond":{"running":%s,"elapsed_s":%d,"max_s":1800},"ota":{"enabled":%s,"watcher":%s,"client_state":"%s","last_check":"%s"},"starkey":{"mode":"%s","watcher":%s},"sli":{"mode":"%s","watcher":%s,"last_event":"%s"},"rclimate":{"seats":"%s","log_enabled":%s,"watcher":%s},"statusbar":{"enabled":%s,"bound":%s},"canlog":{"running":%s,"file":"%s","lines":%d,"size_bytes":%d},"bootlogo":{"preset":"%s","mounted":%s,"cached_bytes":%d,"usb_mp4":"%s"}' \
        "$pc_run" "$pc_el" \
        "$ota_en" "$ota_w" "$(jesc "$ota_cl")" "$(jesc "$ota_last")" \
        "$(jesc "$sk_mode")" "$sk_w" \
        "$(jesc "$sli_mode")" "$sli_w" "$(jesc "$sli_last")" \
        "$(jesc "$rc_seats")" "$rc_log" "$rc_w" \
        "$sb_en" "$sb_bd" \
        "$can_run" "$(jesc "$can_file")" "$can_lines" "$can_size" \
        "$(jesc "$bl_preset")" "$bl_mnt" "$bl_cache" "$(jesc "$bl_usb")"
}

run_bg() {
    if command -v setsid >/dev/null 2>&1; then
        setsid "$@" </dev/null >/dev/null 2>&1 &
    else
        nohup "$@" </dev/null >/dev/null 2>&1 &
    fi
}

cmd_carplay_front() {
    lang=$(get_lang)
    _pop=$(helper_path ioniq-popup.sh)
    if [ -f /tmp/session_appmgr.env ]; then
        . /tmp/session_appmgr.env 2>/dev/null || true
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -f /tmp/session_appmgr ]; then
        DBUS_SESSION_BUS_ADDRESS=$(cat /tmp/session_appmgr 2>/dev/null || echo "")
    fi
    export DBUS_SESSION_BUS_ADDRESS

    if [ "${IONIQAPP_MOCK:-0}" = "1" ] || ! command -v dbus-send >/dev/null 2>&1 || [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        if [ -x "$_pop" ]; then
            if [ "$lang" = "en" ]; then
                run_bg /bin/sh "$_pop" "Apple CarPlay" "No iPhone connected in CarPlay right now." 5000
            elif [ "$lang" = "fr" ]; then
                run_bg /bin/sh "$_pop" "Apple CarPlay" "Aucun iPhone connecté à CarPlay pour le moment." 5000
            else
                run_bg /bin/sh "$_pop" "Apple CarPlay" "Nessun iPhone connesso a CarPlay al momento." 5000
            fi
        fi
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"connected":false,"message":"No phone in CarPlay."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"connected":false,"message":"Aucun téléphone dans CarPlay."}\n'
        else
            printf '{"ok":true,"connected":false,"message":"Nessun iPhone in CarPlay."}\n'
        fi
        return
    fi

    _en=$(dbus-send --session --print-reply --reply-timeout=3000 \
        --dest=com.lge.hyundai.avn.appmanager /Information \
        com.lge.avn.appmanager.info.ask_carplay_play_enable_status 2>&1 | tail -n 1 | tr -s ' ')
    if [ "$(echo "$_en")" = "int32 1" ]; then
        dbus-send --session --print-reply --reply-timeout=3000 \
            --dest=com.lge.hyundai.avn.appmanager /transition \
            com.lge.avn.appmanager.screentransition.request \
            int32:304 int32:110 int32:41 int32:1 int32:0 >/dev/null 2>&1 || true
        log "carplay_front: requested app 110 foreground"
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"connected":true,"message":"Switching to Apple CarPlay."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"connected":true,"message":"Passage à Apple CarPlay."}\n'
        else
            printf '{"ok":true,"connected":true,"message":"Passaggio ad Apple CarPlay."}\n'
        fi
    else
        _aa_en=$(dbus-send --session --print-reply --reply-timeout=3000 \
            --dest=com.lge.hyundai.avn.appmanager /Information \
            com.lge.avn.appmanager.info.ask_androidauto_play_enable_status 2>&1 | tail -n 1 | tr -s ' ')
        if [ "$(echo "$_aa_en")" = "int32 1" ] || [ -f /run/iap2bt/aa.active ]; then
            dbus-send --session --print-reply --reply-timeout=3000 \
                --dest=com.lge.hyundai.avn.appmanager /transition \
                com.lge.avn.appmanager.screentransition.request \
                int32:304 int32:109 int32:41 int32:1 int32:0 >/dev/null 2>&1 || true
            log "carplay_front: requested app 109 (Android Auto) foreground"
            if [ "$lang" = "en" ]; then
                printf '{"ok":true,"connected":true,"message":"Switching to Android Auto."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":true,"connected":true,"message":"Passage à Android Auto."}\n'
            else
                printf '{"ok":true,"connected":true,"message":"Passaggio ad Android Auto."}\n'
            fi
        else
            log "carplay_front: no active CarPlay or Android Auto session (cp=$_en aa=$_aa_en)"
            if [ -x "$_pop" ]; then
                if [ "$lang" = "en" ]; then
                    run_bg /bin/sh "$_pop" "Projection not connected" "Connect your iPhone or Android phone first, then tap again." 6000
                elif [ "$lang" = "fr" ]; then
                    run_bg /bin/sh "$_pop" "Projection non connectée" "Connectez d'abord votre iPhone ou téléphone Android, puis touchez à nouveau." 6000
                else
                    run_bg /bin/sh "$_pop" "Proiezione non connessa" "Collega prima il tuo iPhone o Android, poi tocca di nuovo." 6000
                fi
            fi
            if [ "$lang" = "en" ]; then
                printf '{"ok":true,"connected":false,"message":"No phone connected to CarPlay or Android Auto."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":true,"connected":false,"message":"Aucun téléphone connecté à CarPlay ou Android Auto."}\n'
            else
                printf '{"ok":true,"connected":false,"message":"Nessun telefono connesso a CarPlay o Android Auto."}\n'
            fi
        fi
    fi
}

get_carplay_mode() {
    _m=""
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        [ -f "$BASE/mock_cp_mode" ] && _m=$(tr -d '\r\n ' < "$BASE/mock_cp_mode" 2>/dev/null)
    else
        if [ -f /rw_data/om/iap2/mode.conf ]; then
            _m=$(sed -n 's/^[[:space:]]*mode=//p' /rw_data/om/iap2/mode.conf 2>/dev/null | tr -d '\r\n ' | sed -n '1p')
        fi
        if [ -z "$_m" ] && [ -f "$IAP2_RUN/mode" ]; then
            _m=$(tr -d '\r\n ' < "$IAP2_RUN/mode" 2>/dev/null | sed -n '1p')
        fi
    fi
    case "$(printf '%s' "$_m" | tr 'A-Z' 'a-z')" in
        aa|android*) printf '%s' "aa" ;;
        carplay|cp)  printf '%s' "carplay" ;;
        *)           printf '%s' "both" ;;
    esac
}

cmd_carplay_mode() {
    lang=$(get_lang)
    _raw=$(printf '%s' "${IQ_EXTRA:-both}" | tr 'A-Z' 'a-z' | tr -d '\r\n ')
    case "$_raw" in
        both|carplay|aa) m="$_raw" ;;
        *)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"invalid_mode","message":"Invalid wireless mode (expected both, carplay, or aa)."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"invalid_mode","message":"Mode sans fil non valide (attendu : both, carplay ou aa)."}\n'
            else
                printf '{"ok":false,"error":"invalid_mode","message":"Modalita wireless non valida (atteso: both, carplay o aa)."}\n'
            fi
            return
            ;;
    esac
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        mkdir -p "$BASE" 2>/dev/null || true
        printf '%s\n' "$m" > "$BASE/mock_cp_mode" 2>/dev/null || true
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":false,"message":"Wireless mode set to %s (mock)."}\n' "$m" "$m"
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":false,"message":"Mode sans fil réglé sur %s (mock)."}\n' "$m" "$m"
        else
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":false,"message":"Modalita wireless impostata su %s (mock)."}\n' "$m" "$m"
        fi
        return
    fi
    mkdir -p /rw_data/om/iap2 "$IAP2_RUN" 2>/dev/null || true
    printf 'mode=%s\n' "$m" > /rw_data/om/iap2/mode.conf
    chmod 666 /rw_data/om/iap2/mode.conf 2>/dev/null || true
    chsmack -a '*' /rw_data/om/iap2/mode.conf 2>/dev/null || true
    printf '%s\n' "$m" > "$IAP2_RUN/mode"
    chmod 644 "$IAP2_RUN/mode" 2>/dev/null || true
    chsmack -a '*' "$IAP2_RUN/mode" 2>/dev/null || true
    printf '0\n' > /rw_data/om/iap2/boot.trial 2>/dev/null || true
    chsmack -a '_' /rw_data/om/iap2/boot.trial 2>/dev/null || true
    sync 2>/dev/null || true
    log "carplay_mode: saved mode=$m"
    if ap_is_actually_running || pidof iap2bt >/dev/null 2>&1; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Wireless mode saved (%s). Toggle Wireless Projection off/on or reboot to apply."}\n' "$m" "$m"
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Mode sans fil enregistré (%s). Désactivez/réactivez CarPlay sans fil ou redémarrez pour appliquer."}\n' "$m" "$m"
        else
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Modalita wireless salvata (%s). Riavvia o spegni/riaccendi CarPlay Wireless per applicare."}\n' "$m" "$m"
        fi
    else
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Wireless mode saved (%s). It will apply on next start or reboot."}\n' "$m" "$m"
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Mode sans fil enregistré (%s). Il sera appliqué au prochain lancement ou redémarrage."}\n' "$m" "$m"
        else
            printf '{"ok":true,"wireless_mode":"%s","reboot_required":true,"message":"Modalita wireless salvata (%s). Verra applicata al prossimo avvio o riavvio."}\n' "$m" "$m"
        fi
    fi
}

cmd_precond_start() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-precond.sh)
    res=$(/bin/sh "$_h" start 2>/dev/null || echo "err")
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"running":true,"state":"%s","message":"Battery pre-conditioning requested (starts in ~1 min if pack < 21 C)."}\n' "$(jesc "$res")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"running":true,"state":"%s","message":"Préconditionnement batterie demandé (début dans ~1 min si batterie < 21 C)."}\n' "$(jesc "$res")"
    else
        printf '{"ok":true,"running":true,"state":"%s","message":"Precondizionamento batteria richiesto (avvio in ~1 min se batteria < 21 C)."}\n' "$(jesc "$res")"
    fi
}

cmd_precond_stop() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-precond.sh)
    /bin/sh "$_h" stop >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"running":false,"message":"Battery pre-conditioning stopped."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"running":false,"message":"Préconditionnement batterie arrêté."}\n'
    else
        printf '{"ok":true,"running":false,"message":"Precondizionamento batteria arrestato."}\n'
    fi
}

cmd_precond_toggle() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-precond.sh)
    _src=${IQ_EXTRA:-bar}
    case "$_src" in bar|star|ui) ;; *) _src="bar" ;; esac
    # Run toggle detached if called from statusbar so popup never stalls HTTP worker
    if [ "$_src" = "bar" ]; then
        if [ "$(/bin/sh "$_h" state 2>/dev/null)" = "on" ]; then
            _next=false
        else
            _next=true
        fi
        run_bg /bin/sh "$_h" toggle bar
        printf '{"ok":true,"running":%s,"message":"Pre-conditioning toggled."}\n' "$_next"
        return
    fi
    res=$(/bin/sh "$_h" toggle "$_src" 2>/dev/null || echo "stopped")
    if [ "$res" = "started" ]; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"running":true,"message":"Battery pre-conditioning requested."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"running":true,"message":"Préconditionnement batterie demandé."}\n'
        else
            printf '{"ok":true,"running":true,"message":"Precondizionamento batteria richiesto."}\n'
        fi
    else
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"running":false,"message":"Battery pre-conditioning stopped."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"running":false,"message":"Préconditionnement batterie arrêté."}\n'
        else
            printf '{"ok":true,"running":false,"message":"Precondizionamento batteria arrestato."}\n'
        fi
    fi
}

cmd_ota_enable() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-ota.sh)
    res=$(/bin/sh "$_h" on 2>/dev/null || echo "armed")
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"enabled":true,"state":"%s","message":"OTA updates blocked (Bluelink & SOS unaffected)."}\n' "$(jesc "$res")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"enabled":true,"state":"%s","message":"Mises à jour OTA bloquées (Bluelink et SOS non affectés)."}\n' "$(jesc "$res")"
    else
        printf '{"ok":true,"enabled":true,"state":"%s","message":"Aggiornamenti OTA bloccati (Bluelink e SOS restano attivi)."}\n' "$(jesc "$res")"
    fi
}

cmd_ota_disable() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-ota.sh)
    /bin/sh "$_h" off >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"enabled":false,"message":"OTA update guard disabled (stock behavior restored)."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"enabled":false,"message":"Blocage OTA désactivé (comportement d'\''origine rétabli)."}\n'
    else
        printf '{"ok":true,"enabled":false,"message":"Blocco OTA disattivato (comportamento originale ripristinato)."}\n'
    fi
}

cmd_starkey_mode() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-starkey.sh)
    _m=${IQ_EXTRA:-off}
    case "$_m" in
        control|precond|off) ;;
        *) printf '{"ok":false,"error":"invalid_mode","message":"Invalid Star button mode."}\n'; return ;;
    esac
    /bin/sh "$_h" "$_m" >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        case "$_m" in
            control) printf '{"ok":true,"mode":"control","message":"Star button -> Open IONIQ Control (set Star to Home in car Settings)."}\n' ;;
            precond) printf '{"ok":true,"mode":"precond","message":"Star button -> Toggle Battery Pre-conditioning."}\n' ;;
            *)       printf '{"ok":true,"mode":"off","message":"Star button remap disabled (stock action only)."}\n' ;;
        esac
    elif [ "$lang" = "fr" ]; then
        case "$_m" in
            control) printf '{"ok":true,"mode":"control","message":"Bouton Étoile -> Ouvrir IONIQ Control (réglez Étoile sur Accueil dans les Paramètres du véhicule)."}\n' ;;
            precond) printf '{"ok":true,"mode":"precond","message":"Bouton Étoile -> Activer/arrêter le préconditionnement batterie."}\n' ;;
            *)       printf '{"ok":true,"mode":"off","message":"Réaffectation du bouton Étoile désactivée (action d'\''origine uniquement)."}\n' ;;
        esac
    else
        case "$_m" in
            control) printf '{"ok":true,"mode":"control","message":"Tasto Stella -> Apri IONIQ Control (imposta Stella su Home in Impostazioni auto)."}\n' ;;
            precond) printf '{"ok":true,"mode":"precond","message":"Tasto Stella -> Attiva/ferma Precondizionamento batteria."}\n' ;;
            *)       printf '{"ok":true,"mode":"off","message":"Rimappatura tasto Stella disattivata (solo azione di serie)."}\n' ;;
        esac
    fi
}

cmd_sli_mode() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-sli.sh)
    _m=${IQ_EXTRA:-off}
    case "$_m" in
        off|oem|can4ae) ;;
        *) printf '{"ok":false,"error":"invalid_mode","message":"Invalid SLI mode."}\n'; return ;;
    esac
    /bin/sh "$_h" "$_m" >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        case "$_m" in
            oem)    printf '{"ok":true,"mode":"oem","message":"Speed Limit Info on ignition: OEM D-Bus (vrSetISLA) armed."}\n' ;;
            can4ae) printf '{"ok":true,"mode":"can4ae","message":"Speed Limit Info on ignition: CAN 0x04AE + OEM armed (1-shot per ignition)."}\n' ;;
            *)      printf '{"ok":true,"mode":"off","message":"Speed Limit Info auto-switch disabled (stock EU warning)."}\n' ;;
        esac
    elif [ "$lang" = "fr" ]; then
        case "$_m" in
            oem)    printf '{"ok":true,"mode":"oem","message":"Limite de vitesse (SLI) au contact : OEM D-Bus (vrSetISLA) activé."}\n' ;;
            can4ae) printf '{"ok":true,"mode":"can4ae","message":"Limite de vitesse (SLI) au contact : CAN 0x04AE + OEM activé (1 envoi par contact)."}\n' ;;
            *)      printf '{"ok":true,"mode":"off","message":"Bascule auto de la limite de vitesse (SLI) désactivée (alerte UE d'\''origine)."}\n' ;;
        esac
    else
        case "$_m" in
            oem)    printf '{"ok":true,"mode":"oem","message":"Info Limite Velocita (SLI) all accensione: OEM D-Bus (vrSetISLA) attivo."}\n' ;;
            can4ae) printf '{"ok":true,"mode":"can4ae","message":"Info Limite Velocita (SLI) all accensione: CAN 0x04AE + OEM attivo (1 impulso per avvio)."}\n' ;;
            *)      printf '{"ok":true,"mode":"off","message":"Cambio automatico Limite Velocita (SLI) disattivato."}\n' ;;
        esac
    fi
}

cmd_sli_trigger() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-sli.sh)
    res=$(/bin/sh "$_h" trigger 2>/dev/null || echo "err")
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"result":"%s","message":"Speed Limit Information (SLI) single-shot command sent."}\n' "$(jesc "$res")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"result":"%s","message":"Commande limite de vitesse (SLI) envoyée."}\n' "$(jesc "$res")"
    else
        printf '{"ok":true,"result":"%s","message":"Impulso Info Limite Velocita (SLI) inviato."}\n' "$(jesc "$res")"
    fi
}

cmd_rclimate_seats() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-rclimate.sh)
    _lvl=${IQ_EXTRA:-off}
    case "$_lvl" in
        off|6|7|8) ;;
        *) printf '{"ok":false,"error":"invalid_level","message":"Invalid seat level."}\n'; return ;;
    esac
    /bin/sh "$_h" seats "$_lvl" >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        case "$_lvl" in
            6) printf '{"ok":true,"seats":"6","message":"Remote climate front seat heating: Low (level 1)."}\n' ;;
            7) printf '{"ok":true,"seats":"7","message":"Remote climate front seat heating: Medium (level 2)."}\n' ;;
            8) printf '{"ok":true,"seats":"8","message":"Remote climate front seat heating: High (level 3)."}\n' ;;
            *) printf '{"ok":true,"seats":"off","message":"Remote climate front seat heating: OFF."}\n' ;;
        esac
    elif [ "$lang" = "fr" ]; then
        case "$_lvl" in
            6) printf '{"ok":true,"seats":"6","message":"Chauffage sièges avant (clim à distance) : Bas (niveau 1)."}\n' ;;
            7) printf '{"ok":true,"seats":"7","message":"Chauffage sièges avant (clim à distance) : Moyen (niveau 2)."}\n' ;;
            8) printf '{"ok":true,"seats":"8","message":"Chauffage sièges avant (clim à distance) : Haut (niveau 3)."}\n' ;;
            *) printf '{"ok":true,"seats":"off","message":"Chauffage sièges avant (clim à distance) : DÉSACTIVÉ."}\n' ;;
        esac
    else
        case "$_lvl" in
            6) printf '{"ok":true,"seats":"6","message":"Sedili riscaldati clima remoto: Basso (livello 1)."}\n' ;;
            7) printf '{"ok":true,"seats":"7","message":"Sedili riscaldati clima remoto: Medio (livello 2)."}\n' ;;
            8) printf '{"ok":true,"seats":"8","message":"Sedili riscaldati clima remoto: Alto (livello 3)."}\n' ;;
            *) printf '{"ok":true,"seats":"off","message":"Sedili riscaldati clima remoto: OFF."}\n' ;;
        esac
    fi
}

cmd_rclimate_log() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-rclimate.sh)
    _v=${IQ_EXTRA:-off}
    case "$_v" in
        on|1|true) _v="on" ;;
        *)         _v="off" ;;
    esac
    /bin/sh "$_h" log "$_v" >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        [ "$_v" = "on" ] && printf '{"ok":true,"log_enabled":true,"message":"Remote climate logging enabled."}\n' \
                         || printf '{"ok":true,"log_enabled":false,"message":"Remote climate logging disabled."}\n'
    elif [ "$lang" = "fr" ]; then
        [ "$_v" = "on" ] && printf '{"ok":true,"log_enabled":true,"message":"Log clim à distance activé."}\n' \
                         || printf '{"ok":true,"log_enabled":false,"message":"Log clim à distance désactivé."}\n'
    else
        [ "$_v" = "on" ] && printf '{"ok":true,"log_enabled":true,"message":"Log clima remoto attivato."}\n' \
                         || printf '{"ok":true,"log_enabled":false,"message":"Log clima remoto disattivato."}\n'
    fi
}

cmd_statusbar_enable() {
    lang=$(get_lang)
    rm -f "$BASE/no_statusbar" 2>/dev/null || true
    [ -x "$BIN_DIR/ioniqapp-boot.sh" ] && /bin/sh "$BIN_DIR/ioniqapp-boot.sh" bind-statusbar >/dev/null 2>&1 || true
    sync 2>/dev/null || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"enabled":true,"message":"Status bar shortcuts enabled (active on newly launched apps & next boot)."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"enabled":true,"message":"Raccourcis de la barre d'\''état activés (actifs dans les nouvelles apps et au prochain démarrage)."}\n'
    else
        printf '{"ok":true,"enabled":true,"message":"Pulsanti rapidi barra di stato attivati (attivi sulle nuove app e al prossimo avvio)."}\n'
    fi
}

cmd_statusbar_disable() {
    lang=$(get_lang)
    printf '1\n' > "$BASE/no_statusbar"
    chmod 644 "$BASE/no_statusbar" 2>/dev/null || true
    chsmack -a '_' "$BASE/no_statusbar" 2>/dev/null || true
    [ -x "$BIN_DIR/ioniqapp-boot.sh" ] && /bin/sh "$BIN_DIR/ioniqapp-boot.sh" unbind-statusbar >/dev/null 2>&1 || true
    sync 2>/dev/null || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"enabled":false,"message":"Status bar shortcuts disabled (stock bar restored on reload/reboot)."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"enabled":false,"message":"Raccourcis de la barre d'\''état désactivés (barre d'\''origine au redémarrage)."}\n'
    else
        printf '{"ok":true,"enabled":false,"message":"Pulsanti rapidi barra di stato disattivati (barra originale al riavvio)."}\n'
    fi
}

cmd_popup_test() {
    lang=$(get_lang)
    _pop=$(helper_path ioniq-popup.sh)
    if [ "$lang" = "en" ]; then
        run_bg /bin/sh "$_pop" "IONIQ Control" "Native Hyundai system notification pop-up works!" 5000
        printf '{"ok":true,"message":"Native system pop-up sent."}\n'
    elif [ "$lang" = "fr" ]; then
        run_bg /bin/sh "$_pop" "IONIQ Control" "La notification système native Hyundai fonctionne !" 5000
        printf '{"ok":true,"message":"Notification système native envoyée."}\n'
    else
        run_bg /bin/sh "$_pop" "IONIQ Control" "Notifica nativa di sistema Hyundai funzionante!" 5000
        printf '{"ok":true,"message":"Notifica nativa di sistema inviata."}\n'
    fi
}

cmd_canlog_start() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-canlog.sh)
    res=$(/bin/sh "$_h" on 2>/dev/null || echo "err:failed")
    case "$res" in
        err:no_dlt_convert)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"no_dlt","message":"CAN logger unavailable: dlt-convert not found."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"no_dlt","message":"Logger CAN indisponible : dlt-convert introuvable."}\n'
            else
                printf '{"ok":false,"error":"no_dlt","message":"Logger CAN non disponibile: dlt-convert assente."}\n'
            fi
            return ;;
        err:no_dlt_files)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"no_dlt","message":"CAN logger unavailable: no DLT trace files in /log_data/dltlog."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"no_dlt","message":"Logger CAN indisponible : aucun fichier de trace DLT dans /log_data/dltlog."}\n'
            else
                printf '{"ok":false,"error":"no_dlt","message":"Logger CAN non disponibile: nessun file DLT in /log_data/dltlog."}\n'
            fi
            return ;;
        err:*)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"canlog_failed","message":"Failed to start CAN logger."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"canlog_failed","message":"Échec du démarrage du logger CAN."}\n'
            else
                printf '{"ok":false,"error":"canlog_failed","message":"Avvio logger CAN fallito."}\n'
            fi
            return ;;
    esac
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"running":true,"message":"CAN bus logging started (40 MB cap)."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"running":true,"message":"Enregistrement du bus CAN démarré (max 40 Mo)."}\n'
    else
        printf '{"ok":true,"running":true,"message":"Registrazione bus CAN avviata (limite 40 MB)."}\n'
    fi
}

cmd_canlog_stop() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-canlog.sh)
    /bin/sh "$_h" off >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"running":false,"message":"CAN bus logging stopped and summarized."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"running":false,"message":"Enregistrement du bus CAN arrêté et résumé."}\n'
    else
        printf '{"ok":true,"running":false,"message":"Registrazione bus CAN fermata e riepilogata."}\n'
    fi
}

cmd_canlog_mark() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-canlog.sh)
    _txt=$(printf '%s' "${IQ_EXTRA:-marker}" | tr -cd 'A-Za-z0-9 _.:+-' | cut -c1-80)
    [ -n "$_txt" ] || _txt="marker"
    res=$(/bin/sh "$_h" mark "$_txt" 2>/dev/null || echo "not_running")
    if [ "$res" = "not_running" ]; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":false,"error":"not_running","message":"Start CAN logging first to drop a marker."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":false,"error":"not_running","message":"Démarrez d'\''abord le logger CAN pour insérer un marqueur."}\n'
        else
            printf '{"ok":false,"error":"not_running","message":"Avvia prima il logger CAN per inserire un marker."}\n'
        fi
        return
    fi
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"message":"Marker saved: %s"}\n' "$(jesc "$_txt")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"message":"Marqueur enregistré : %s"}\n' "$(jesc "$_txt")"
    else
        printf '{"ok":true,"message":"Marker salvato: %s"}\n' "$(jesc "$_txt")"
    fi
}

# Resolve a safe log key ("app/<name>", "can/<name>", "tmp/<name>", "carplay/<name>") -> real file path
resolve_log_path() {
    _key=$1
    case "$_key" in
        *..*|*/*/*) return 1 ;;
    esac
    case "$_key" in
        app/*)
            _fn=${_key#app/}
            printf '%s' "$_fn" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$' || return 1
            echo "$LOG_DIR/$_fn"
            ;;
        can/*)
            _fn=${_key#can/}
            printf '%s' "$_fn" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$' || return 1
            echo "$LOG_DIR/can/$_fn"
            ;;
        tmp/*)
            _fn=${_key#tmp/}
            case "$_fn" in
                ioniqapp.log|ioniqapp-boot.log) echo "/tmp/$_fn" ;;
                *) return 1 ;;
            esac
            ;;
        carplay/*)
            _fn=${_key#carplay/}
            printf '%s' "$_fn" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$' || return 1
            echo "/rw_data/om/$_fn"
            ;;
        *)
            return 1
            ;;
    esac
}

cmd_logs_list() {
    printf '{"ok":true,"files":['
    first=1
    emit_log_entry() {
        _k=$1; _p=$2; _g=$3
        [ -f "$_p" ] || return 0
        _sz=$(wc -c < "$_p" 2>/dev/null | tr -d ' ' || echo 0)
        case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
        if [ "$first" = "0" ]; then printf ','; fi
        first=0
        printf '{"key":"%s","name":"%s","group":"%s","size":%s}' \
            "$(jesc "$_k")" "$(jesc "${_k#*/}")" "$(jesc "$_g")" "$_sz"
    }
    for _tf in /tmp/ioniqapp.log /tmp/ioniqapp-boot.log; do
        [ -f "$_tf" ] && emit_log_entry "tmp/${_tf##*/}" "$_tf" "system"
    done
    for _af in "$LOG_DIR"/*.log "$LOG_DIR"/*.txt; do
        [ -f "$_af" ] && emit_log_entry "app/${_af##*/}" "$_af" "app"
    done
    for _cf in "$LOG_DIR"/can/*.txt; do
        [ -f "$_cf" ] && emit_log_entry "can/${_cf##*/}" "$_cf" "can"
    done
    if [ -d /rw_data/om ]; then
        for _of in /rw_data/om/*.log /rw_data/om/*.txt /rw_data/om/*.status; do
            [ -f "$_of" ] && emit_log_entry "carplay/${_of##*/}" "$_of" "carplay"
        done
    fi
    printf ']}\n'
}

cmd_logs_read() {
    _key=${IQ_EXTRA:-}
    _p=$(resolve_log_path "$_key" 2>/dev/null || echo "")
    if [ -z "$_p" ] || [ ! -f "$_p" ]; then
        printf '{"ok":false,"error":"not_found","message":"Log file not found."}\n'
        return
    fi
    _sz=$(wc -c < "$_p" 2>/dev/null | tr -d ' ' || echo 0)
    case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
    # Read last 24 KB so JSON-escaped output fits comfortably within MAX_RESP (128 KB)
    _trunc=false
    if [ "$_sz" -gt 24576 ]; then
        _trunc=true
        _body=$(tail -c 24576 "$_p" 2>/dev/null | tr -cd '\11\12\15\40-\176' | jesc_stdin)
    else
        _body=$(tr -cd '\11\12\15\40-\176' < "$_p" 2>/dev/null | jesc_stdin)
    fi
    printf '{"ok":true,"key":"%s","size":%s,"truncated":%s,"content":"%s"}\n' \
        "$(jesc "$_key")" "$_sz" "$_trunc" "$_body"
}

jesc_stdin() {
    awk '
        BEGIN { ORS=""; first=1 }
        {
            gsub(/\\/, "\\\\")
            gsub(/"/, "\\\"")
            gsub(/\r/, "")
            gsub(/\t/, "\\t")
            if (!first) printf "\\n"
            first=0
            printf "%s", $0
        }
    '
}

find_writable_usb() {
    for m in $(awk '$2 ~ "^/media/usb" || $2 ~ "^/run/media" || $2 ~ "^/mnt/usb" {print $2}' /proc/mounts 2>/dev/null); do
        mount -o remount,rw "$m" 2>/dev/null || true
        if ( : > "$m/.iq_wtest" ) 2>/dev/null; then
            rm -f "$m/.iq_wtest" 2>/dev/null || true
            echo "$m"
            return 0
        fi
    done
    # Mock fallback for VM testing
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        mkdir -p /tmp/mock-usb 2>/dev/null || true
        echo "/tmp/mock-usb"
        return 0
    fi
    return 1
}

cmd_logs_export() {
    lang=$(get_lang)
    _sel=${IQ_EXTRA:-}
    _usb=$(find_writable_usb 2>/dev/null || echo "")
    if [ -z "$_usb" ]; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":false,"error":"no_usb","message":"No writable USB stick found. Insert a FAT/exFAT drive and try again."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":false,"error":"no_usb","message":"Aucune clé USB inscriptible trouvée. Insérez une clé FAT/exFAT et réessayez."}\n'
        else
            printf '{"ok":false,"error":"no_usb","message":"Nessuna chiavetta USB scrivibile trovata. Inserisci una USB FAT/exFAT e riprova."}\n'
        fi
        return
    fi
    _col=$(helper_path collect_logs.sh)
    if [ -z "$_sel" ] && [ -f "$_col" ]; then
        # Generate full privacy-redacted ioniqApp-bugreport.txt + ioniqApp-logs.tar.gz + IONIQAPP-LOGS-READY.txt
        COLLECT_NO_POPUP=1 /bin/sh "$_col" "$_usb" >/dev/null 2>&1 || true
        # Also export any full CAN capture .txt files (redacted) if present
        if ls "$LOG_DIR"/can/*.txt >/dev/null 2>&1; then
            _cdest="$_usb/ioniq-can-$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo 0)"
            mkdir -p "$_cdest" 2>/dev/null || true
            for _cf in "$LOG_DIR"/can/*.txt; do
                [ -f "$_cf" ] && /bin/sh "$_col" --redact-stdin < "$_cf" > "$_cdest/${_cf##*/}" 2>/dev/null || true
            done
        fi
        sync 2>/dev/null || true
        _kb=$(( ($(wc -c < "$_usb/ioniqApp-bugreport.txt" 2>/dev/null | tr -d ' ' || echo 0) + 1023) / 1024 ))
        log "logs_export: wrote privacy-redacted ioniqApp-bugreport.txt (${_kb} KB) + ioniqApp-logs.tar.gz to $_usb"
        if [ "$lang" = "en" ]; then
            printf '{"ok":true,"count":2,"kb":%d,"folder":"ioniqApp-bugreport.txt","message":"Saved privacy-redacted ioniqApp-bugreport.txt (%d KB) & logs archive to USB."}\n' \
                "$_kb" "$_kb"
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":true,"count":2,"kb":%d,"folder":"ioniqApp-bugreport.txt","message":"ioniqApp-bugreport.txt (%d Ko, données privées masquées) et archive des logs enregistrés sur USB."}\n' \
                "$_kb" "$_kb"
        else
            printf '{"ok":true,"count":2,"kb":%d,"folder":"ioniqApp-bugreport.txt","message":"Salvato ioniqApp-bugreport.txt (%d KB, dati privati rimossi) e archivio log su USB."}\n' \
                "$_kb" "$_kb"
        fi
        return
    fi

    _dest="$_usb/ioniq-logs-$(date '+%Y%m%d-%H%M%S' 2>/dev/null || echo 0)"
    mkdir -p "$_dest" 2>/dev/null || true
    _n=0; _kb=0
    copy_one() {
        _k=$1; _src=$2
        [ -f "$_src" ] || return 0
        _sub=${_k%%/*}
        _bn=${_k#*/}
        mkdir -p "$_dest/$_sub" 2>/dev/null || true
        if [ -f "$_col" ]; then
            /bin/sh "$_col" --redact-stdin < "$_src" > "$_dest/$_sub/$_bn" 2>/dev/null || cp -f "$_src" "$_dest/$_sub/$_bn" 2>/dev/null || return 0
        else
            cp -f "$_src" "$_dest/$_sub/$_bn" 2>/dev/null || return 0
        fi
        _n=$((_n + 1))
        _s=$(wc -c < "$_dest/$_sub/$_bn" 2>/dev/null | tr -d ' ' || echo 0)
        _kb=$((_kb + _s / 1024))
    }
    if [ -n "$_sel" ]; then
        _p=$(resolve_log_path "$_sel" 2>/dev/null || echo "")
        [ -n "$_p" ] && copy_one "$_sel" "$_p"
    else
        for _tf in /tmp/ioniqapp.log /tmp/ioniqapp-boot.log; do
            [ -f "$_tf" ] && copy_one "tmp/${_tf##*/}" "$_tf"
        done
        for _af in "$LOG_DIR"/*.log "$LOG_DIR"/*.txt; do
            [ -f "$_af" ] && copy_one "app/${_af##*/}" "$_af"
        done
        for _cf in "$LOG_DIR"/can/*.txt; do
            [ -f "$_cf" ] && copy_one "can/${_cf##*/}" "$_cf"
        done
        if [ -d /rw_data/om ]; then
            for _of in /rw_data/om/*.log /rw_data/om/*.txt /rw_data/om/*.status; do
                [ -f "$_of" ] && copy_one "carplay/${_of##*/}" "$_of"
            done
        fi
    fi
    sync 2>/dev/null || true
    _dir_short=${_dest#"$_usb"/}
    log "logs_export: copied $_n files (${_kb} KB) to $_dest"
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"count":%d,"kb":%d,"folder":"%s","message":"Exported %d redacted file(s) (%d KB) to USB (%s)."}\n' \
            "$_n" "$_kb" "$(jesc "$_dir_short")" "$_n" "$_kb" "$(jesc "$_dir_short")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"count":%d,"kb":%d,"folder":"%s","message":"%d fichier(s) expurgé(s) exporté(s) (%d Ko) sur USB (%s)."}\n' \
            "$_n" "$_kb" "$(jesc "$_dir_short")" "$_n" "$_kb" "$(jesc "$_dir_short")"
    else
        printf '{"ok":true,"count":%d,"kb":%d,"folder":"%s","message":"Esportati %d file redatti (%d KB) su USB (%s)."}\n' \
            "$_n" "$_kb" "$(jesc "$_dir_short")" "$_n" "$_kb" "$(jesc "$_dir_short")"
    fi
}

cmd_logs_delete() {
    lang=$(get_lang)
    _key=${IQ_EXTRA:-}
    _p=$(resolve_log_path "$_key" 2>/dev/null || echo "")
    if [ -z "$_p" ] || [ ! -f "$_p" ]; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":false,"error":"not_found","message":"File not found."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":false,"error":"not_found","message":"Fichier introuvable."}\n'
        else
            printf '{"ok":false,"error":"not_found","message":"File non trovato."}\n'
        fi
        return
    fi
    # Refuse deleting active CAN capture
    _h_can=$(helper_path ioniq-canlog.sh)
    if [ -x "$_h_can" ] && [ "$(/bin/sh "$_h_can" state 2>/dev/null)" = "on" ]; then
        _cur_can=$(cat /run/ioniqapp/canlog.cur 2>/dev/null || echo "")
        if [ "$_p" = "$_cur_can" ]; then
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"in_use","message":"Cannot delete active CAN capture. Stop CAN logging first."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"in_use","message":"Impossible de supprimer la capture CAN active. Arrêtez d'\''abord le logger CAN."}\n'
            else
                printf '{"ok":false,"error":"in_use","message":"Impossibile eliminare la cattura CAN attiva. Ferma prima il logger."}\n'
            fi
            return
        fi
    fi
    case "$_key" in
        tmp/*) : > "$_p" 2>/dev/null || true ;;
        *)     rm -f "$_p" 2>/dev/null || true ;;
    esac
    sync 2>/dev/null || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"message":"Deleted %s."}\n' "$(jesc "${_key#*/}")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"message":"%s supprimé."}\n' "$(jesc "${_key#*/}")"
    else
        printf '{"ok":true,"message":"Eliminato %s."}\n' "$(jesc "${_key#*/}")"
    fi
}

cmd_usb_list() {
    printf '{"ok":true,"files":['
    first=1
    _mounts=$(awk '$2 ~ "^/media/usb" || $2 ~ "^/run/media" || $2 ~ "^/mnt/usb" {print $2}' /proc/mounts 2>/dev/null)
    if [ -z "$_mounts" ] && [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        mkdir -p /tmp/mock-usb 2>/dev/null || true
        if [ ! -f /tmp/mock-usb/demo_info.sh ]; then
            printf '#!/bin/sh\necho "Hello from USB stick! Uptime: $(uptime)"\necho "RESULT: Demo USB script completed OK"\n' > /tmp/mock-usb/demo_info.sh
        fi
        _mounts="/tmp/mock-usb"
    fi
    for m in $_mounts; do
        [ -d "$m" ] || continue
        for f in "$m"/*.sh "$m"/*/*.sh; do
            [ -f "$f" ] || continue
            _bn=${f##*/}
            case "$_bn" in ._*) continue ;; esac
            _sz=$(wc -c < "$f" 2>/dev/null | tr -d ' ' || echo 0)
            case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
            if [ "$first" = "0" ]; then printf ','; fi
            first=0
            printf '{"path":"%s","name":"%s","mount":"%s","size":%s}' \
                "$(jesc "$f")" "$(jesc "$_bn")" "$(jesc "$m")" "$_sz"
        done
    done
    printf ']}\n'
}

cmd_usb_run() {
    lang=$(get_lang)
    _path=${IQ_EXTRA:-}
    case "$_path" in
        *..*)
            printf '{"ok":false,"error":"invalid_path","message":"Invalid file path."}\n'
            return ;;
        /media/usb/*|/run/media/*|/mnt/usb/*|/tmp/mock-usb/*) ;;
        *)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"invalid_path","message":"Only scripts on mounted USB drives can be executed."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"invalid_path","message":"Seuls les scripts sur des clés USB montées peuvent être exécutés."}\n'
            else
                printf '{"ok":false,"error":"invalid_path","message":"Solo gli script su chiavette USB montate possono essere eseguiti."}\n'
            fi
            return ;;
    esac
    if [ ! -f "$_path" ]; then
        if [ "$lang" = "en" ]; then
            printf '{"ok":false,"error":"not_found","message":"USB script not found."}\n'
        elif [ "$lang" = "fr" ]; then
            printf '{"ok":false,"error":"not_found","message":"Script USB introuvable."}\n'
        else
            printf '{"ok":false,"error":"not_found","message":"Script USB non trovato."}\n'
        fi
        return
    fi
    _bn=${_path##*/}
    _rundir="$BASE/run"
    _log="$LOG_DIR/usb-run.log"
    _pop=$(helper_path ioniq-popup.sh)
    mkdir -p "$_rundir" "$LOG_DIR" 2>/dev/null || true
    cp -f "$_path" "$_rundir/$_bn" 2>/dev/null || {
        printf '{"ok":false,"error":"copy_failed","message":"Failed to stage USB file."}\n'
        return
    }
    chmod 755 "$_rundir/$_bn" 2>/dev/null || true
    chsmack -a '_' "$_rundir/$_bn" 2>/dev/null || true

    # Launch detached so long scripts never hit HTTP timeout; writes usb-run.log + native popup on exit
    run_bg /bin/sh -c '
        F=$1; BN=$2; L=$3; POP=$4; LANG=$5
        {
            echo "[$(date "+%Y-%m-%d %H:%M:%S" 2>/dev/null || echo 0)] RUN $BN (uid $(id -u))"
            "$F"; rc=$?
            if [ "$rc" -eq 126 ] || [ "$rc" -eq 127 ]; then
                /bin/sh "$F"; rc=$?
            fi
            echo "[exit $rc]"
        } > "$L" 2>&1
        chsmack -a "_" "$L" 2>/dev/null || true
        sync 2>/dev/null || true
        res=$(grep -a "RESULT:" "$L" 2>/dev/null | tail -n 1 | sed "s/.*RESULT: *//")
        [ -n "$res" ] || res=$(grep -a -v "^\[exit " "$L" 2>/dev/null | grep -a "[^[:space:]]" | tail -n 1)
        if [ -x "$POP" ]; then
            if [ "$rc" = "0" ]; then
                if [ "$LANG" = "en" ]; then
                    /bin/sh "$POP" "$BN - Finished" "${res:-Completed OK} (see Logs: usb-run.log)" 9000
                elif [ "$LANG" = "fr" ]; then
                    /bin/sh "$POP" "$BN - Terminé" "${res:-Exécution OK} (voir Logs : usb-run.log)" 9000
                else
                    /bin/sh "$POP" "$BN - Completato" "${res:-Eseguito OK} (vedi Log: usb-run.log)" 9000
                fi
            else
                if [ "$LANG" = "en" ]; then
                    /bin/sh "$POP" "$BN - Failed (exit $rc)" "${res:-Error} (see Logs: usb-run.log)" 10000
                elif [ "$LANG" = "fr" ]; then
                    /bin/sh "$POP" "$BN - Échec (exit $rc)" "${res:-Erreur} (voir Logs : usb-run.log)" 10000
                else
                    /bin/sh "$POP" "$BN - Errore (exit $rc)" "${res:-Errore} (vedi Log: usb-run.log)" 10000
                fi
            fi
        fi
    ' _ "$_rundir/$_bn" "$_bn" "$_log" "$_pop" "$lang"

    log "usb_run: started $_path -> $_log"
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"message":"Started %s as root (output -> usb-run.log)."}\n' "$(jesc "$_bn")"
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"message":"%s lancé en root (sortie -> usb-run.log)."}\n' "$(jesc "$_bn")"
    else
        printf '{"ok":true,"message":"Avviato %s come root (output -> usb-run.log)."}\n' "$(jesc "$_bn")"
    fi
}

cmd_bootlogo_set() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-bootlogo.sh)
    _p=${IQ_EXTRA:-stock}
    res=$(/bin/sh "$_h" apply "$_p" 2>/dev/null || echo "err:failed")
    case "$res" in
        ok:*)
            _ap=${res#ok:}
            if [ "$lang" = "en" ]; then
                [ "$_ap" = "stock" ] && printf '{"ok":true,"preset":"stock","message":"Stock Hyundai boot animation restored."}\n' \
                                     || printf '{"ok":true,"preset":"%s","message":"Boot logo set to %s (active on next boot)."}\n' "$(jesc "$_ap")" "$(jesc "$_ap")"
            elif [ "$lang" = "fr" ]; then
                [ "$_ap" = "stock" ] && printf '{"ok":true,"preset":"stock","message":"Animation de démarrage Hyundai d'\''origine rétablie."}\n' \
                                     || printf '{"ok":true,"preset":"%s","message":"Logo de démarrage réglé sur %s (actif au prochain démarrage)."}\n' "$(jesc "$_ap")" "$(jesc "$_ap")"
            else
                [ "$_ap" = "stock" ] && printf '{"ok":true,"preset":"stock","message":"Animazione di avvio Hyundai originale ripristinata."}\n' \
                                     || printf '{"ok":true,"preset":"%s","message":"Logo avvio impostato su %s (attivo al prossimo riavvio)."}\n' "$(jesc "$_ap")" "$(jesc "$_ap")"
            fi
            ;;
        err:no_usb_mp4)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"no_usb_mp4","message":"No valid .mp4 (< 50 MB) found on USB and no cached custom video."}\n'
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"no_usb_mp4","message":"Aucun .mp4 valide (< 50 Mo) sur USB et aucune vidéo personnalisée en cache."}\n'
            else
                printf '{"ok":false,"error":"no_usb_mp4","message":"Nessun file .mp4 valido (< 50 MB) su USB e nessun video in cache."}\n'
            fi
            ;;
        err:missing_preset)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"missing_preset","message":"Preset video %s.mp4 not found in /app/bin."}\n' "$(jesc "$_p")"
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"missing_preset","message":"Vidéo préréglée %s.mp4 introuvable dans /app/bin."}\n' "$(jesc "$_p")"
            else
                printf '{"ok":false,"error":"missing_preset","message":"Video preset %s.mp4 non trovato in /app/bin."}\n' "$(jesc "$_p")"
            fi
            ;;
        *)
            if [ "$lang" = "en" ]; then
                printf '{"ok":false,"error":"apply_failed","message":"Failed to apply boot logo (%s)."}\n' "$(jesc "$res")"
            elif [ "$lang" = "fr" ]; then
                printf '{"ok":false,"error":"apply_failed","message":"Impossible d'\''appliquer le logo de démarrage (%s)."}\n' "$(jesc "$res")"
            else
                printf '{"ok":false,"error":"apply_failed","message":"Impossibile applicare il logo di avvio (%s)."}\n' "$(jesc "$res")"
            fi
            ;;
    esac
}

cmd_bootlogo_restore() {
    lang=$(get_lang)
    _h=$(helper_path ioniq-bootlogo.sh)
    /bin/sh "$_h" restore >/dev/null 2>&1 || true
    if [ "$lang" = "en" ]; then
        printf '{"ok":true,"preset":"stock","message":"Restored factory Hyundai boot animation."}\n'
    elif [ "$lang" = "fr" ]; then
        printf '{"ok":true,"preset":"stock","message":"Animation de démarrage Hyundai d'\''usine rétablie."}\n'
    else
        printf '{"ok":true,"preset":"stock","message":"Animazione di avvio Hyundai di fabbrica ripristinata."}\n'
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
            ssh_cmd_m=""
            [ -n "$M_WIFI_IP" ] && ssh_cmd_m="ssh -p $SSH_PORT sinon@$M_WIFI_IP"
            cp_wmode=$(get_carplay_mode)
            t12_json=$(emit_tier12_status_json)
            printf '{"ok":true,"mock":true,"settings":{"lang":"%s"},"confirm":{"skip_enabled":%s,"bound":%s},%s,"carplay":{"installed":true,"autostart":%s,"service_enabled":true,"shim_loaded":%s,"iap2bt_running":%s,"ap_active":%s,"starting":false,"wiredboot":false,"hudshim_loaded":true,"hudshim_active":%s,"hudshim_enabled":true,"ap_ssid":"IONIQ6-CarPlay","reboot_pending":%s,"ev_soc":"","wireless_mode":"%s"},"ssh":{"running":%s,"port":%d,"binary_present":true,"ip":"%s","cmd":"%s"},"wifi":{"has_radio":true,"iface":"wlan0","mode":"%s","connected":%s,"ssid":"%s","bssid":"%s","ipv4":"%s","ipv6_ll":"fe80::292:a5ff:fe5d:5b5e","mac":"00:92:a5:5d:5b:5e","freq_mhz":%d,"channel":%d,"signal_dbm":%d,"signal_bars":%d,"wpa_state":"%s","security":"%s","gateway":"%s","ap_clients":%d,"rx_bytes":1843200,"tx_bytes":4920110},"system":{"uptime_s":%s,"hostname":"%s","fw_version":"CE_E.EUR.S5W_L.001.001.260128","car_type":"55","lcd_type":"4"}}\n' \
                "$cur_lang" "$cf_en" "$cf_bd" "$t12_json" \
                "$cp_auto_b" "$cp_shim_b" "$cp_ap_b" "$cp_ap_b" "$cp_ap_b" "$cp_rb_b" "$(jesc "$cp_wmode")" \
                "$ssh_b" "$SSH_PORT" "$(jesc "$M_WIFI_IP")" "$(jesc "$ssh_cmd_m")" \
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
        carplay_hudshim_on)
            printf '{"ok":true,"hudshim_enabled":true,"message":"Filtro TBT Cluster/HUD attivato."}\n'
            ;;
        carplay_hudshim_off)
            printf '{"ok":true,"hudshim_enabled":false,"message":"Filtro TBT Cluster/HUD disattivato (pass-through)."}\n'
            ;;
        carplay_switch)
            printf '{"ok":true,"message":"[VM Mock] Switch CarPlay inviato a %s."}\n' "$(jesc "${IQ_EXTRA:-}")"
            ;;
        carplay_mode)
            cmd_carplay_mode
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
            printf '{"ssid":"Casa_5G","bssid":"aa:bb:cc:11:22:33","freq_mhz":5180,"channel":36,"signal_dbm":-48,"signal_bars":4,"security":"WPA2","bands":"2.4 + 5 GHz","saved":%s},' "$s1"
            printf '{"ssid":"iPhone di Ian","bssid":"aa:bb:cc:44:55:66","freq_mhz":5220,"channel":44,"signal_dbm":-56,"signal_bars":3,"security":"WPA2/WPA3","bands":"5 GHz","saved":%s},' "$s2"
            printf '{"ssid":"Garage_WiFi","bssid":"aa:bb:cc:77:88:99","freq_mhz":2437,"channel":6,"signal_dbm":-68,"signal_bars":2,"security":"WPA2","bands":"2.4 GHz","saved":%s},' "$s3"
            printf '{"ssid":"Guest_Open","bssid":"aa:bb:cc:aa:bb:cc","freq_mhz":2412,"channel":1,"signal_dbm":-81,"signal_bars":1,"security":"OPEN","bands":"2.4 GHz","saved":false}'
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
        carplay_front)     cmd_carplay_front ;;
        precond_start)     cmd_precond_start ;;
        precond_stop)      cmd_precond_stop ;;
        precond_toggle)    cmd_precond_toggle ;;
        ota_enable)        cmd_ota_enable ;;
        ota_disable)       cmd_ota_disable ;;
        starkey_mode)      cmd_starkey_mode ;;
        sli_mode)          cmd_sli_mode ;;
        sli_trigger)       cmd_sli_trigger ;;
        rclimate_seats)    cmd_rclimate_seats ;;
        rclimate_log)      cmd_rclimate_log ;;
        statusbar_enable)  cmd_statusbar_enable ;;
        statusbar_disable) cmd_statusbar_disable ;;
        popup_test)        cmd_popup_test ;;
        canlog_start)      cmd_canlog_start ;;
        canlog_stop)       cmd_canlog_stop ;;
        canlog_mark)       cmd_canlog_mark ;;
        logs_list)         cmd_logs_list ;;
        logs_read)         cmd_logs_read ;;
        logs_export)       cmd_logs_export ;;
        logs_delete)       cmd_logs_delete ;;
        usb_list)          cmd_usb_list ;;
        usb_run)           cmd_usb_run ;;
        bootlogo_set)      cmd_bootlogo_set ;;
        bootlogo_restore)  cmd_bootlogo_restore ;;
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
    [ ! -f "$IAP2_RUN/cpaac.off" ] || return 1
    if grep -q '/app/lib/libCarPlayAppFramework.so' /proc/mounts 2>/dev/null; then
        return 0
    fi
    _app_p=$(pidof AppProjection 2>/dev/null | awk '{print $1}')
    [ -n "$_app_p" ] && grep -q "loaded into pid $_app_p " "$IAP2_RUN/cpaac.log" 2>/dev/null
}

hudshim_is_loaded() {
    _mmp=$(pidof micommanager_userspace 2>/dev/null | awk '{print $1}')
    [ -n "$_mmp" ] && grep -q '/rw_data/om/mm/libdlt.real.so' "/proc/$_mmp/maps" 2>/dev/null
}

hudshim_is_active() {
    hudshim_is_loaded && [ ! -f "$IAP2_RUN/hudshim.off" ]
}

resolve_carplay_ssid() {
    for _cf in /rw_data/om/b/iap2bt.conf /rw_data/om/iap2/boot.conf /rw_data/om/iap2/AP.txt; do
        if [ -f "$_cf" ]; then
            _s=$(sed -n 's/^ssid=//p' "$_cf" 2>/dev/null | tr -d '\r' | sed -n '1p')
            [ -n "$_s" ] && { printf '%s' "$_s"; return 0; }
        fi
    done
    for _af in /rw_data/om/iap2/boot-ap.conf /etc/wpa_supplicant/wpa_ap.conf; do
        if [ -f "$_af" ]; then
            _s=$(sed -n 's/^[[:space:]]*ssid="\([^"]*\)".*/\1/p' "$_af" 2>/dev/null | tr -d '\r' | sed -n '1p')
            [ -n "$_s" ] && { printf '%s' "$_s"; return 0; }
        fi
    done
    _vbt=$(tr -d '\r\n' < /app/data/vbt/VBTConfig.json 2>/dev/null | sed -n 's/.*"Default Device Name"[^"]*"\([^"]*\)".*/\1/p')
    case "$_vbt" in
        *[Ii]nster*)                printf '%s' "Inster-CarPlay" ;;
        *[Ii][Oo][Nn][Ii][Qq]*5*)   printf '%s' "IONIQ5-CarPlay" ;;
        *[Ii][Oo][Nn][Ii][Qq]*6*)   printf '%s' "IONIQ6-CarPlay" ;;
        *[Ee][Vv]6*)                printf '%s' "EV6-CarPlay" ;;
        *[Nn]iro*)                  printf '%s' "Niro-CarPlay" ;;
        *[Ss]portage*)              printf '%s' "Sportage-CarPlay" ;;
        *[Cc]eed*|*[Xx][Cc]eed*)    printf '%s' "Ceed-CarPlay" ;;
        *[Ss]orento*)               printf '%s' "Sorento-CarPlay" ;;
        *[Kk]ia*)                   printf '%s' "Kia-CarPlay" ;;
        *[Ii]30*)                   printf '%s' "i30-CarPlay" ;;
        *[Ee]lantra*|*[Aa]vante*)   printf '%s' "Elantra-CarPlay" ;;
        *)                          printf '%s' "Hyundai-CarPlay" ;;
    esac
}

ensure_wifi_driver() {
    W=$(first_wl)
    if [ -n "$W" ]; then
        printf '%s' "$W"
        return 0
    fi
    log "loading bcmdhd driver with Gen5W_L firmware/nvram args"
    modprobe cfg80211 2>> "$LOG_FILE" || true
    modprobe bcmdhd firmware_path=/lib/firmware/bcmdhd/rtecdc.bin nvram_path=/lib/firmware/bcmdhd/nvram.txt iface_name=wlan0 2>> "$LOG_FILE" || \
        insmod "/lib/modules/$(uname -r)/kernel/drivers/net/wireless/bcmdhd/bcmdhd.ko" firmware_path=/lib/firmware/bcmdhd/rtecdc.bin nvram_path=/lib/firmware/bcmdhd/nvram.txt iface_name=wlan0 2>> "$LOG_FILE" || \
        modprobe bcmdhd 2>> "$LOG_FILE" || true
    _wi=0
    while [ "$_wi" -lt 40 ]; do
        W=$(first_wl)
        [ -n "$W" ] && { printf '%s' "$W"; return 0; }
        sleep 0.25 2>/dev/null || sleep 1
        _wi=$((_wi + 1))
    done
    return 1
}

stop_udhcpc() {
    _if=$1
    if [ -n "$_if" ] && [ -f "/run/udhcpc.$_if.pid" ]; then
        _up=$(cat "/run/udhcpc.$_if.pid" 2>/dev/null || echo "")
        [ -n "$_up" ] && kill "$_up" 2>/dev/null || true
        rm -f "/run/udhcpc.$_if.pid" 2>/dev/null || true
    fi
    [ -n "$_if" ] && pkill -f "udhcpc.*$_if" 2>/dev/null || true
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

# Stop live CarPlay AP + ap_keeper + iap2bt + dhcpd + dltkeeper + sniff + flight_watch WITHOUT touching libcpaac.so or /tmp/vbtd!
stop_carplay_ap_live() {
    log "stopping live CarPlay AP, ap_keeper, dhcpd, iap2bt, flight_watch"
    # Prevent owner-access.service 10s watchdog from respawning a rogue AP over client Wi-Fi
    systemctl stop owner-access.service 2>/dev/null || true
    for pf in "$IAP2_RUN/apkeeper.pid" "$IAP2_RUN/bootrun.pid" "$IAP2_RUN/dhcpd.pid" "$IAP2_RUN/pid" "$IAP2_RUN/wpa5.pid" "$IAP2_RUN/chanmon.pid" "$IAP2_RUN/dltkeeper.pid" "$IAP2_RUN/sniff.pid" "$IAP2_RUN/flightwatch.pid" "$IAP2_RUN/flightwatch-dbus.pid"; do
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
    pkill -f 'flight_watch\.sh' 2>/dev/null || true
    pkill -x iap2bt 2>/dev/null || killall iap2bt 2>/dev/null || true
    killall udhcpd dnsmasq 2>/dev/null || true
    _ap_p=$(ap_wpa_pids)
    if [ -n "$_ap_p" ]; then
        for p in $_ap_p; do kill "$p" 2>/dev/null || true; done
        sleep 1
        for p in $(ap_wpa_pids); do kill -9 "$p" 2>/dev/null || true; done
    fi
    rm -f /var/run/wpa_supplicant/wlan0 /tmp/wpa_ap_ctrl/wlan0 2>/dev/null || true
    # Release cluster TBT filter while CarPlay is paused so stock AppNavi compass works cleanly
    mkdir -p "$IAP2_RUN" 2>/dev/null || true
    : > "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    chmod 644 "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    chsmack -a '*' "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    rm -f /run/om_hud_own 2>/dev/null || true
    W=$(first_wl)
    if [ -n "$W" ]; then
        stop_udhcpc "$W"
        ip -4 addr flush dev "$W" 2>/dev/null || true
        ensure_managed_mode "$W"
    fi
}

# Race-free Wi-Fi operation lock (atomic mkdir + uptime-based stale reap; no BusyBox find -mmin)
acquire_wifi_lock() {
    _now=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s %s\n' "$$" "$_now" > "$LOCK_DIR/pid" 2>/dev/null || true
        return 0
    fi
    sleep 1
    _now=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)
    _info=$(cat "$LOCK_DIR/pid" 2>/dev/null || echo "")
    lpid=$(printf '%s' "$_info" | awk '{print $1}')
    lts=$(printf '%s' "$_info" | awk '{print $2}')
    if [ -n "$lpid" ] && kill -0 "$lpid" 2>/dev/null && grep -q 'ioniqapp-ctl' "/proc/$lpid/cmdline" 2>/dev/null; then
        case "$lts" in
            ''|*[!0-9]*) return 1 ;;
            *)
                if [ "$((_now - lts))" -lt 60 ]; then
                    return 1
                fi
                ;;
        esac
    fi
    rm -rf "$LOCK_DIR" 2>/dev/null || true
    if mkdir "$LOCK_DIR" 2>/dev/null; then
        printf '%s %s\n' "$$" "$_now" > "$LOCK_DIR/pid" 2>/dev/null || true
        return 0
    fi
    return 1
}

release_wifi_lock() {
    _cur=$(awk '{print $1}' "$LOCK_DIR/pid" 2>/dev/null || echo "")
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
    cp_wiredboot=false; [ -f /rw_data/om/iap2/wiredboot ] && cp_wiredboot=true
    cp_starting=false
    if [ -f "$IAP2_RUN/bootrun.pid" ]; then
        _brp=$(cat "$IAP2_RUN/bootrun.pid" 2>/dev/null || echo "")
        [ -n "$_brp" ] && kill -0 "$_brp" 2>/dev/null && cp_starting=true
    fi
    cp_hud_loaded=false; hudshim_is_loaded && cp_hud_loaded=true
    cp_hud_active=false; hudshim_is_active && cp_hud_active=true
    cp_hud_enabled=true; [ -f /rw_data/om/iap2/nohudshim ] && cp_hud_enabled=false
    ev_soc=$(cat /rw_data/om/ev-soc 2>/dev/null | tr -d '\r\n' || echo "")

    ap_ssid=$(resolve_carplay_ssid)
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
            [ -n "$wd" ] && wifi_ssid=$(printf '%s' "$wd" | unescape_ssid)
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
                if [ -z "$wifi_ssid" ]; then
                    _raw_s=$(printf '%s\n' "$iwlink" | sed -n 's/^[[:space:]]*SSID: //p' | sed -n '1p')
                    [ -n "$_raw_s" ] && wifi_ssid=$(printf '%s' "$_raw_s" | unescape_ssid)
                fi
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
    ssh_ip="$wifi_ip"
    ssh_cmd=""
    [ -n "$ssh_ip" ] && ssh_cmd="ssh -p $SSH_PORT sinon@$ssh_ip"

    up=$(cut -d. -f1 /proc/uptime 2>/dev/null || echo 0)
    hn=$(hostname 2>/dev/null || echo Gen5W)
    fw_ver=$(tr -d '\r\n' < /etc/version.txt 2>/dev/null | sed -n '1p')
    car_type=$(tr -d '\r\n' < /sys/module/micom/parameters/car_type 2>/dev/null || echo "")
    lcd_type=$(tr -d '\r\n' < /sys/module/micom/parameters/lcd_type 2>/dev/null || echo "")
    cur_lang=$(get_lang)
    cf_en=false; confirm_skip_enabled && cf_en=true
    cf_bd=false; confirm_is_bound && cf_bd=true
    cp_wmode=$(get_carplay_mode)
    t12_json=$(emit_tier12_status_json)

    printf '{"ok":true,"mock":false,"settings":{"lang":"%s"},"confirm":{"skip_enabled":%s,"bound":%s},%s,"carplay":{"installed":%s,"autostart":%s,"service_enabled":%s,"shim_loaded":%s,"iap2bt_running":%s,"ap_active":%s,"starting":%s,"wiredboot":%s,"hudshim_loaded":%s,"hudshim_active":%s,"hudshim_enabled":%s,"ap_ssid":"%s","reboot_pending":%s,"ev_soc":"%s","wireless_mode":"%s"},"ssh":{"running":%s,"port":%d,"binary_present":%s,"ip":"%s","cmd":"%s"},"wifi":{"has_radio":%s,"iface":"%s","mode":"%s","connected":%s,"ssid":"%s","bssid":"%s","ipv4":"%s","ipv6_ll":"%s","mac":"%s","freq_mhz":%d,"channel":%d,"signal_dbm":%d,"signal_bars":%d,"wpa_state":"%s","security":"%s","gateway":"%s","ap_clients":%d,"rx_bytes":%s,"tx_bytes":%s},"system":{"uptime_s":%s,"hostname":"%s","fw_version":"%s","car_type":"%s","lcd_type":"%s"}}\n' \
        "$cur_lang" "$cf_en" "$cf_bd" "$t12_json" \
        "$cp_installed" "$cp_autostart" "$cp_svc" "$cp_shim" "$cp_iap2bt" "$ap_active" "$cp_starting" "$cp_wiredboot" \
        "$cp_hud_loaded" "$cp_hud_active" "$cp_hud_enabled" "$(jesc "$ap_ssid")" "$cp_reboot_pending" "$(jesc "$ev_soc")" "$(jesc "$cp_wmode")" \
        "$ssh_run" "$SSH_PORT" "$ssh_bin" "$(jesc "$ssh_ip")" "$(jesc "$ssh_cmd")" \
        "$has_radio" "$(jesc "${W:-wlan0}")" "$(jesc "$wifi_mode")" "$wifi_conn" \
        "$(jesc "$wifi_ssid")" "$(jesc "$wifi_bssid")" "$(jesc "$wifi_ip")" "$(jesc "$wifi_ip6")" "$(jesc "$wifi_mac")" \
        "${wifi_freq:-0}" "${wifi_chan:-0}" "${wifi_sig:-0}" "${wifi_bars:-0}" \
        "$(jesc "$wifi_state")" "$(jesc "$wifi_sec")" "$(jesc "$wifi_gw")" "${ap_clients:-0}" \
        "${wifi_rx:-0}" "${wifi_tx:-0}" "${up:-0}" "$(jesc "$hn")" "$(jesc "$fw_ver")" "$(jesc "$car_type")" "$(jesc "$lcd_type")"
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

    # Keep autostart armed so next boot also loads libcpaac.so cleanly; clear wiredboot/cpaac.off
    mkdir -p /rw_data/om/iap2 2>/dev/null
    rm -f /rw_data/om/iap2/wiredboot "$IAP2_RUN/cpaac.off" 2>/dev/null || true
    printf '1\n' > /rw_data/om/iap2/autostart
    echo 0 > /rw_data/om/iap2/boot.trial
    [ -f /rw_data/om/iap2/hudshim.trial ] && echo 0 > /rw_data/om/iap2/hudshim.trial
    chsmack -a '_' /rw_data/om/iap2/autostart /rw_data/om/iap2/boot.trial 2>/dev/null || true
    [ -f /rw_data/om/iap2/hudshim.trial ] && chsmack -a '_' /rw_data/om/iap2/hudshim.trial 2>/dev/null || true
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

    # Re-enable HUD shim unless user explicitly disabled it via nohudshim
    [ -f /rw_data/om/iap2/nohudshim ] || rm -f "$IAP2_RUN/hudshim.off" 2>/dev/null || true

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

    # Wait up to 22s for AP to come up (wl COUNTRY + saved/5GHz AP probing can take 10-20s)
    i=0
    ap_up=0
    while [ $i -lt 22 ]; do
        if ap_is_actually_running; then ap_up=1; break; fi
        kill -0 "$br_pid" 2>/dev/null || break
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
        printf '{"ok":false,"error":"not_installed","message":"Bundle addioCable non installato."}\n'
        return
    fi
    mkdir -p /rw_data/om/iap2 2>/dev/null
    rm -f /rw_data/om/iap2/wiredboot "$IAP2_RUN/cpaac.off" 2>/dev/null || true
    printf '1\n' > /rw_data/om/iap2/autostart
    echo 0 > /rw_data/om/iap2/boot.trial
    [ -f /rw_data/om/iap2/hudshim.trial ] && echo 0 > /rw_data/om/iap2/hudshim.trial
    chsmack -a '_' /rw_data/om/iap2/autostart /rw_data/om/iap2/boot.trial 2>/dev/null || true
    [ -f /rw_data/om/iap2/hudshim.trial ] && chsmack -a '_' /rw_data/om/iap2/hudshim.trial 2>/dev/null || true
    ensure_carplay_service_enabled
    sync 2>/dev/null || true
    printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: ATTIVO."}\n'
}

cmd_carplay_autostart_off() {
    rm -f /rw_data/om/iap2/autostart 2>/dev/null
    sync 2>/dev/null || true
    printf '{"ok":true,"message":"Avvio automatico CarPlay al boot: DISATTIVO."}\n'
}

cmd_carplay_hudshim_on() {
    mkdir -p /rw_data/om/iap2 "$IAP2_RUN" 2>/dev/null || true
    rm -f /rw_data/om/iap2/nohudshim "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    [ -f /rw_data/om/iap2/hudshim.trial ] && { echo 0 > /rw_data/om/iap2/hudshim.trial; chsmack -a '_' /rw_data/om/iap2/hudshim.trial 2>/dev/null || true; }
    sync 2>/dev/null || true
    log "carplay_hudshim_on: enabled (loaded=$(hudshim_is_loaded && echo 1 || echo 0))"
    printf '{"ok":true,"hudshim_enabled":true,"message":"Filtro TBT Cluster/HUD attivato."}\n'
}

cmd_carplay_hudshim_off() {
    mkdir -p /rw_data/om/iap2 "$IAP2_RUN" 2>/dev/null || true
    printf '1\n' > /rw_data/om/iap2/nohudshim
    : > "$IAP2_RUN/hudshim.off"
    chmod 644 /rw_data/om/iap2/nohudshim "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    chsmack -a '_' /rw_data/om/iap2/nohudshim 2>/dev/null || true
    chsmack -a '*' "$IAP2_RUN/hudshim.off" 2>/dev/null || true
    rm -f /run/om_hud_own 2>/dev/null || true
    sync 2>/dev/null || true
    log "carplay_hudshim_off: live pass-through active + nohudshim set"
    printf '{"ok":true,"hudshim_enabled":false,"message":"Filtro TBT Cluster/HUD disattivato (pass-through live)."}\n'
}

cmd_carplay_switch() {
    addr=${IQ_EXTRA:-}
    if [ -z "$addr" ]; then
        printf '{"ok":false,"error":"empty_addr","message":"Indirizzo Bluetooth mancante."}\n'
        return
    fi
    enc_addr=$(printf '%s' "$addr" | sed 's/:/%3A/g')
    WGET=""
    if [ -x "$BASE/bin/busybox" ]; then WGET="$BASE/bin/busybox wget"
    elif command -v wget >/dev/null 2>&1; then WGET="wget"; fi
    if [ -z "$WGET" ]; then
        printf '{"ok":false,"error":"no_wget","message":"wget non disponibile per contattare iap2bt :7099."}\n'
        return
    fi
    res=$($WGET -qO- -T 3 "http://127.0.0.1:7099/switch?addr=$enc_addr" 2>/dev/null || echo "")
    if [ -n "$res" ]; then
        log "carplay_switch: addr=$addr res=$res"
        printf '{"ok":true,"message":"Switch CarPlay inviato a %s."}\n' "$(jesc "$addr")"
    else
        printf '{"ok":false,"error":"switch_failed","message":"iap2bt (:7099) non raggiungibile."}\n'
    fi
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
    LC_ALL=C awk '
        function hexv(c,    p) {
            p = index("0123456789abcdef", tolower(c))
            return p > 0 ? p - 1 : -1
        }
        function unesc(s,    out, i, n, c, c2, h1, h2) {
            out = ""; i = 1; n = length(s)
            while (i <= n) {
                c = substr(s, i, 1)
                if (c == "\\" && i < n) {
                    c2 = substr(s, i + 1, 1)
                    if (c2 == "x" && i + 3 <= n) {
                        h1 = hexv(substr(s, i + 2, 1))
                        h2 = hexv(substr(s, i + 3, 1))
                        if (h1 >= 0 && h2 >= 0) {
                            out = out sprintf("%c", h1 * 16 + h2)
                            i += 4
                            continue
                        }
                    } else if (c2 == "\\") { out = out "\\"; i += 2; continue }
                    else if (c2 == "\"") { out = out "\""; i += 2; continue }
                    else if (c2 == "t") { out = out "\t"; i += 2; continue }
                }
                out = out c
                i++
            }
            return out
        }
        BEGIN {
            bssid=""; ssid=""; freq=0; sig=-99; has_rsn=0; has_wpa=0; has_psk=0; has_sae=0; has_priv=0
        }
        /^__IQ_SAVED__\t/ {
            s = $0; sub(/^__IQ_SAVED__\t/, "", s)
            if (s != "") saved[s] = 1
            next
        }
        function calc_sec() {
            if (has_sae && (has_psk || has_wpa)) return "WPA2/WPA3"
            if (has_sae) return "WPA3-SAE"
            if (has_rsn) return "WPA2"
            if (has_wpa) return "WPA"
            if (has_priv) return "WEP"
            return "OPEN"
        }
        function flush_bss(    sec, is5, cur5, pick) {
            if (ssid != "" && ssid !~ /^\\x00/) {
                ds = unesc(ssid)
                sec = calc_sec()
                if (freq >= 5000) seen5[ds] = 1
                else if (freq >= 2400) seen24[ds] = 1
                if (!(ds in best_sig)) {
                    pick = 1
                } else {
                    is5 = (freq >= 5000) ? 1 : 0
                    cur5 = (best_freq[ds] >= 5000) ? 1 : 0
                    if (is5 && !cur5 && sig >= -72) pick = 1
                    else if (!is5 && cur5 && best_sig[ds] >= -72) pick = 0
                    else pick = (sig > best_sig[ds]) ? 1 : 0
                }
                if (pick) {
                    best_sig[ds] = sig
                    best_bssid[ds] = bssid
                    best_freq[ds] = freq
                    best_sec[ds] = sec
                }
            }
        }
        /^BSS / {
            flush_bss()
            bssid = $2; sub(/\(.*/, "", bssid)
            ssid=""; freq=0; sig=-99; has_rsn=0; has_wpa=0; has_psk=0; has_sae=0; has_priv=0
            next
        }
        /^[[:space:]]*freq:/ { freq = int($2); next }
        /^[[:space:]]*signal:/ { sig = int($2); next }
        /^[[:space:]]*SSID:/ {
            s = $0; sub(/^[[:space:]]*SSID: ?/, "", s)
            ssid = s
            next
        }
        /RSN:/ { has_rsn = 1; next }
        /WPA:/ { has_wpa = 1; next }
        /Authentication suites:/ {
            if ($0 ~ /PSK/) has_psk = 1
            if ($0 ~ /SAE/) has_sae = 1
            next
        }
        /SAE/ { has_sae = 1; next }
        /Privacy/ { has_priv = 1; next }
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
                chan = (freq >= 2412 && freq <= 2472) ? int((freq - 2407)/5) : (freq == 2484 ? 14 : (freq >= 5180 ? int((freq - 5000)/5) : 0))
                bars = (sig >= -55) ? 4 : (sig >= -67 ? 3 : (sig >= -78 ? 2 : (sig >= -88 ? 1 : 0)))
                bands = (seen24[s] && seen5[s]) ? "2.4 + 5 GHz" : (seen5[s] ? "5 GHz" : "2.4 GHz")
                es = s; gsub(/\\/, "\\\\", es); gsub(/"/, "\\\"", es); gsub(/\t/, "\\t", es)
                if (i > 1) printf ","
                printf "{\"ssid\":\"%s\",\"bssid\":\"%s\",\"freq_mhz\":%d,\"channel\":%d,\"signal_dbm\":%d,\"signal_bars\":%d,\"security\":\"%s\",\"bands\":\"%s\",\"saved\":%s}",
                    es, best_bssid[s], freq, chan, sig, bars, best_sec[s], bands, (s in saved ? "true" : "false")
            }
            printf "]}\n"
        }
    '
}

parse_wpa_scan() {
    LC_ALL=C awk -F '\t' '
        function hexv(c,    p) {
            p = index("0123456789abcdef", tolower(c))
            return p > 0 ? p - 1 : -1
        }
        function unesc(s,    out, i, n, c, c2, h1, h2) {
            out = ""; i = 1; n = length(s)
            while (i <= n) {
                c = substr(s, i, 1)
                if (c == "\\" && i < n) {
                    c2 = substr(s, i + 1, 1)
                    if (c2 == "x" && i + 3 <= n) {
                        h1 = hexv(substr(s, i + 2, 1))
                        h2 = hexv(substr(s, i + 3, 1))
                        if (h1 >= 0 && h2 >= 0) {
                            out = out sprintf("%c", h1 * 16 + h2)
                            i += 4
                            continue
                        }
                    } else if (c2 == "\\") { out = out "\\"; i += 2; continue }
                    else if (c2 == "\"") { out = out "\""; i += 2; continue }
                    else if (c2 == "t") { out = out "\t"; i += 2; continue }
                }
                out = out c
                i++
            }
            return out
        }
        /^__IQ_SAVED__\t/ {
            s = $0; sub(/^__IQ_SAVED__\t/, "", s)
            if (s != "") saved[s] = 1
            next
        }
        /^bssid \/ / { next }
        {
            bssid=$1; freq=int($2); sig=int($3); flags=$4
            raw_ssid = $0; sub(/^([^\t]*\t){4}/, "", raw_ssid)
            if (raw_ssid == "" || raw_ssid ~ /^\\x00/) next
            ds = unesc(raw_ssid)
            sec = "OPEN"
            if (flags ~ /SAE/ && flags ~ /PSK/) sec = "WPA2/WPA3"
            else if (flags ~ /SAE/) sec = "WPA3-SAE"
            else if (flags ~ /WPA2|RSN/) sec = "WPA2"
            else if (flags ~ /WPA/) sec = "WPA"
            else if (flags ~ /WEP/) sec = "WEP"
            if (freq >= 5000) seen5[ds] = 1
            else if (freq >= 2400) seen24[ds] = 1
            if (!(ds in best_sig)) {
                pick = 1
            } else {
                is5 = (freq >= 5000) ? 1 : 0
                cur5 = (best_freq[ds] >= 5000) ? 1 : 0
                if (is5 && !cur5 && sig >= -72) pick = 1
                else if (!is5 && cur5 && best_sig[ds] >= -72) pick = 0
                else pick = (sig > best_sig[ds]) ? 1 : 0
            }
            if (pick) {
                best_sig[ds] = sig
                best_bssid[ds] = bssid
                best_freq[ds] = freq
                best_sec[ds] = sec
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
                chan = (freq >= 2412 && freq <= 2472) ? int((freq - 2407)/5) : (freq == 2484 ? 14 : (freq >= 5180 ? int((freq - 5000)/5) : 0))
                bars = (sig >= -55) ? 4 : (sig >= -67 ? 3 : (sig >= -78 ? 2 : (sig >= -88 ? 1 : 0)))
                bands = (seen24[s] && seen5[s]) ? "2.4 + 5 GHz" : (seen5[s] ? "5 GHz" : "2.4 GHz")
                es = s; gsub(/\\/, "\\\\", es); gsub(/"/, "\\\"", es); gsub(/\t/, "\\t", es)
                if (i > 1) printf ","
                printf "{\"ssid\":\"%s\",\"bssid\":\"%s\",\"freq_mhz\":%d,\"channel\":%d,\"signal_dbm\":%d,\"signal_bars\":%d,\"security\":\"%s\",\"bands\":\"%s\",\"saved\":%s}",
                    es, best_bssid[s], freq, chan, sig, bars, best_sec[s], bands, (s in saved ? "true" : "false")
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
    W=$(ensure_wifi_driver || echo "")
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

    # Attempt 2: wpa_cli scan (NEVER kill an already-connected station supplicant!)
    cdir="$WPA_CTRL"
    _sta_now=$(sta_wpa_pids)
    if [ -n "$_sta_now" ] && [ -e "$WPA_CTRL/$W" ]; then
        cdir="$WPA_CTRL"
    elif [ -n "$_sta_now" ] && [ -e "/var/run/wpa_supplicant/$W" ]; then
        cdir="/var/run/wpa_supplicant"
    elif [ -z "$_sta_now" ]; then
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
    ssid_bytes=$(printf '%s' "$ssid" | wc -c | tr -d ' ')
    if [ "$ssid_bytes" -gt 32 ]; then
        printf '{"ok":false,"error":"invalid_ssid","message":"Nome rete (SSID) troppo lungo (max 32 byte)."}\n'
        return
    fi

    if [ "$use_saved" = "1" ] && [ -z "$psk" ]; then
        if ! saved_has "$ssid"; then
            printf '{"ok":false,"error":"missing_psk","message":"Rete non salvata: inserisci la password."}\n'
            return
        fi
        psk=$(saved_get_psk "$ssid" || echo "")
        ssec=$(saved_get_sec "$ssid" || echo "")
        if [ -z "$psk" ] && [ "$ssec" != "OPEN" ]; then
            printf '{"ok":false,"error":"missing_psk","message":"Password salvata mancante: inserisci la password."}\n'
            return
        fi
    fi

    # Validate PSK length BEFORE touching CarPlay AP!
    if [ -n "$psk" ]; then
        psk_len=${#psk}
        if [ "$psk_len" -lt 8 ] || [ "$psk_len" -gt 64 ]; then
            printf '{"ok":false,"error":"invalid_psk","message":"Password Wi-Fi non valida (minimo 8, massimo 63 caratteri)."}\n'
            return
        fi
        if [ "$psk_len" -eq 64 ] && ! printf '%s' "$psk" | grep -qE '^[0-9a-fA-F]{64}$'; then
            printf '{"ok":false,"error":"invalid_psk","message":"Password Wi-Fi non valida (max 63 caratteri oppure 64 cifre esadecimali)."}\n'
            return
        fi
    fi

    W=$(ensure_wifi_driver || echo "")
    if [ -z "$W" ]; then
        printf '{"ok":false,"error":"no_radio","message":"Nessuna interfaccia Wi-Fi disponibile."}\n'
        return
    fi

    if ! acquire_wifi_lock; then
        printf '{"ok":false,"error":"busy","message":"Operazione Wi-Fi gia in corso. Attendi..."}\n'
        return
    fi
    trap 'release_wifi_lock' EXIT INT TERM

    ap_was_running=false
    ap_is_actually_running && ap_was_running=true
    log "wifi_connect: ssid=[$ssid] psk_len=${#psk} ap_was_running=$ap_was_running"

    # Free wlan0 cleanly from CarPlay AP, ap_keeper, owner-access, and OEM supplicantmanager (zero reboot!)
    stop_carplay_ap_live
    stop_udhcpc "$W"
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

    # Encode SSID as hex (immune to \, ", spaces, UTF-8 / iPhone smart apostrophe in wpa_supplicant v2.5)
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
        [ -n "$psk_line" ] || psk_line="psk=\"$(wesc "$psk")\""
        cat > /tmp/wpa.conf <<EOF
ctrl_interface=$WPA_CTRL
update_config=1
network={
    $ssid_line
    $psk_line
    key_mgmt=WPA-PSK
    proto=RSN WPA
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
    nl_started=0
    hs_fail=0
    for drv in nl80211 wext; do
        # Only try legacy wext if nl80211 failed to open its control socket
        if [ "$drv" = "wext" ] && [ "$nl_started" = "1" ]; then
            break
        fi
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
        wpa_supplicant -B -i "$W" -c /tmp/wpa.conf -D "$drv" >> "$LOG_FILE" 2>&1 || true
        sleep 1
        if [ ! -e "$WPA_CTRL/$W" ]; then
            log "wifi_connect: wpa_supplicant -D $drv did not create $WPA_CTRL/$W"
            pkill -f "wpa_supplicant.*$W" 2>/dev/null || true
            continue
        fi
        [ "$drv" = "nl80211" ] && nl_started=1
        max_wait=12
        [ "$drv" = "wext" ] && max_wait=8
        i=0
        saw_hs=0
        hs_drops=0
        while [ $i -lt $max_wait ]; do
            st=$(wpa_cli -p "$WPA_CTRL" -i "$W" status 2>/dev/null | sed -n 's/^wpa_state=//p')
            if [ "$st" = "COMPLETED" ]; then
                ok=1
                break
            elif [ "$st" = "4WAY_HANDSHAKE" ] || [ "$st" = "GROUP_HANDSHAKE" ]; then
                saw_hs=1
            elif [ "$saw_hs" = "1" ] && [ "$st" = "DISCONNECTED" ]; then
                hs_drops=$((hs_drops + 1))
                saw_hs=0
                if [ "$hs_drops" -ge 2 ]; then
                    hs_fail=1
                    log "wifi_connect: 4-way handshake failed twice for [$ssid] (wrong PSK)"
                    break
                fi
            fi
            i=$((i + 1))
            sleep 1
        done
        [ $ok -eq 1 ] && break
        pkill -f "wpa_supplicant.*$W" 2>/dev/null || true
        sleep 1
        rm -f "$WPA_CTRL/$W" 2>/dev/null || true
        [ $hs_fail -eq 1 ] && break
    done

    if [ $ok -ne 1 ]; then
        log "wifi_connect: association failed for [$ssid] (hs_fail=$hs_fail)"
        if [ "$hs_fail" = "1" ]; then
            printf '{"ok":false,"error":"assoc_failed","ap_was_running":%s,"message":"Password errata per %s."}\n' "$ap_was_running" "$(jesc "$ssid")"
        else
            printf '{"ok":false,"error":"assoc_failed","ap_was_running":%s,"message":"Connessione a %s fallita (password errata, WPA3-only o segnale assente)."}\n' "$ap_was_running" "$(jesc "$ssid")"
        fi
        return
    fi

    ip4=""
    DHCP_SCRIPT="$BASE/bin/udhcpc.script"
    DHCP_PID="/run/udhcpc.$W.pid"
    # Use background renewal (-b -R -p) so DHCP leases stay alive across long sessions
    if [ -x "$BASE/bin/busybox" ] && [ -x "$DHCP_SCRIPT" ]; then
        "$BASE/bin/busybox" udhcpc -i "$W" -s "$DHCP_SCRIPT" -b -R -p "$DHCP_PID" -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
    elif command -v udhcpc >/dev/null 2>&1; then
        if [ -x "$DHCP_SCRIPT" ]; then
            udhcpc -i "$W" -s "$DHCP_SCRIPT" -b -R -p "$DHCP_PID" -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        else
            udhcpc -i "$W" -b -R -p "$DHCP_PID" -t 5 -T 2 >> "$LOG_FILE" 2>&1 || true
        fi
        ip4=$(ip -o -4 addr show dev "$W" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | sed -n '1p')
    fi
    # Safe static fallback for home LAN if DHCP did not respond (reads ip=/gw= from wifi.txt if set)
    if [ -z "$ip4" ] && [ -f "$LAN_DIR/wifi.txt" ]; then
        lan_ssid=$(sed -n 's/^ssid=//p' "$LAN_DIR/wifi.txt" 2>/dev/null | tr -d '\r' | sed -n '1p')
        if [ -n "$lan_ssid" ] && [ "$ssid" = "$lan_ssid" ]; then
            lan_ip=$(sed -n 's/^ip=//p' "$LAN_DIR/wifi.txt" 2>/dev/null | tr -d '\r' | sed -n '1p')
            lan_gw=$(sed -n 's/^gw=//p' "$LAN_DIR/wifi.txt" 2>/dev/null | tr -d '\r' | sed -n '1p')
            [ -n "$lan_ip" ] || lan_ip="192.168.68.150/24"
            case "$lan_ip" in */*) ;; *) lan_ip="$lan_ip/24" ;; esac
            ip -4 addr flush dev "$W" 2>/dev/null || true
            ip addr add "$lan_ip" brd + dev "$W" 2>/dev/null || true
            [ -n "$lan_gw" ] && ip route replace default via "$lan_gw" dev "$W" metric 20 2>/dev/null || true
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
    [ -n "$W" ] && stop_udhcpc "$W"
    _sta_p=$(sta_wpa_pids)
    if [ -n "$_sta_p" ]; then
        for p in $_sta_p; do kill "$p" 2>/dev/null || true; done
        sleep 1
        for p in $(sta_wpa_pids); do kill -9 "$p" 2>/dev/null || true; done
    fi
    [ -n "$W" ] && rm -f "$WPA_CTRL/$W" 2>/dev/null || true
    [ -n "$W" ] && ip route del default dev "$W" 2>/dev/null || true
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
    carplay_hudshim_on)    cmd_carplay_hudshim_on ;;
    carplay_hudshim_off)   cmd_carplay_hudshim_off ;;
    carplay_switch)        cmd_carplay_switch ;;
    carplay_mode)          cmd_carplay_mode ;;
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
    carplay_front)         cmd_carplay_front ;;
    precond_start)         cmd_precond_start ;;
    precond_stop)          cmd_precond_stop ;;
    precond_toggle)        cmd_precond_toggle ;;
    ota_enable)            cmd_ota_enable ;;
    ota_disable)           cmd_ota_disable ;;
    starkey_mode)          cmd_starkey_mode ;;
    sli_mode)              cmd_sli_mode ;;
    sli_trigger)           cmd_sli_trigger ;;
    rclimate_seats)        cmd_rclimate_seats ;;
    rclimate_log)          cmd_rclimate_log ;;
    statusbar_enable)      cmd_statusbar_enable ;;
    statusbar_disable)     cmd_statusbar_disable ;;
    popup_test)            cmd_popup_test ;;
    canlog_start)          cmd_canlog_start ;;
    canlog_stop)           cmd_canlog_stop ;;
    canlog_mark)           cmd_canlog_mark ;;
    logs_list)             cmd_logs_list ;;
    logs_read)             cmd_logs_read ;;
    logs_export)           cmd_logs_export ;;
    logs_delete)           cmd_logs_delete ;;
    usb_list)              cmd_usb_list ;;
    usb_run)               cmd_usb_run ;;
    bootlogo_set)          cmd_bootlogo_set ;;
    bootlogo_restore)      cmd_bootlogo_restore ;;
    *)                     printf '{"ok":false,"error":"unknown_action"}\n' ;;
esac
