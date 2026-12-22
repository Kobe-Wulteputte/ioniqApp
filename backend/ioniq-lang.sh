#!/bin/sh
# ioniq-lang.sh - Translated backend messages; sourced by the other scripts, not run directly.
# Texts live in lang_<code>.txt next to it. The caller sets SETTINGS_FILE (and optionally LANG_DIR).
LANG_DIR=${LANG_DIR:-${0%/*}}

# A language exists when it has a lang_<code>.txt file
is_lang() {
    case "$1" in ''|*[!a-z]*) return 1 ;; esac
    [ -f "$LANG_DIR/lang_$1.txt" ]
}

get_lang() {
    _v=$(sed -n 's/^LANG=//p' "$SETTINGS_FILE" 2>/dev/null | tr -d '\r' | sed -n '1p')
    if is_lang "$_v"; then echo "$_v"; else echo "en"; fi
}

# msg <key> [printf args...]: text in the current language, English if the key is missing
msg() {
    _k=$1; shift
    _t=$(sed -n "s/^$_k=//p" "$LANG_DIR/lang_$(get_lang).txt" 2>/dev/null)
    [ -n "$_t" ] || _t=$(sed -n "s/^$_k=//p" "$LANG_DIR/lang_en.txt" 2>/dev/null)
    # shellcheck disable=SC2059
    printf "${_t:-$_k}" "$@"
}
