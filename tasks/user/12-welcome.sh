#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
# 12 - Welcome message + per-user timers (first-login niceties)
#
#   * generates ~/.config/doris/welcome.txt from the kit (tools/mkwelcome.sh)
#   * ensures ~/bin/doris-welcome exists (task 10 owns updates)
#   * arms the show-once welcome until its marker exists; pulls never re-arm/re-show
set -Euo pipefail
export DORIS_DIR="${DORIS_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
source "$DORIS_DIR/lib.sh"

header "WELCOME + PER-USER TIMERS"

announce "THE WELCOME MAT" "The kit writes you a welcome: the one-time credential tasks listed plain, shown once at first login, never a nag - while the security profile the system half installed stays on duty without asking you anything."

USER_STATE_DIR="$DORIS_USER_STATE"
WELCOME_MARKER="$USER_STATE_DIR/welcome-shown"
ensure_dir "$USER_STATE_DIR"

# ── 1. Generate the welcome text from the kit ────────────────
# Refresh welcome.txt only when its rendered content changed; a pull that
# does not affect the welcome leaves the file and its mtime alone.
if [[ -x "$DORIS_DIR/tools/mkwelcome.sh" ]]; then
    welcome_tmp="$(mktemp "$USER_STATE_DIR/.welcome.XXXXXX")"
    chmod 644 "$welcome_tmp" 2>/dev/null || true
    if "$DORIS_DIR/tools/mkwelcome.sh" > "$welcome_tmp" 2>>"$ERROR_FILE"; then
        if [[ -f "$USER_STATE_DIR/welcome.txt" ]] && cmp -s "$welcome_tmp" "$USER_STATE_DIR/welcome.txt"; then
            rm -f "$welcome_tmp"
            log "Welcome text unchanged ($USER_STATE_DIR/welcome.txt)."
        else
            mv -f "$welcome_tmp" "$USER_STATE_DIR/welcome.txt"
            log "Welcome text generated ($USER_STATE_DIR/welcome.txt, $(wc -l < "$USER_STATE_DIR/welcome.txt") lines)."
        fi
    else
        rm -f "$welcome_tmp"
        warn "Welcome generation had problems."
    fi
else
    warn "tools/mkwelcome.sh missing - no welcome text generated."
fi

# ── 2. Ensure the welcome runner exists in ~/bin ────────────
# Task 10's manifest owns install/update/preserve policy for files in bin/.
# This fallback only fills a genuinely missing runner (e.g. --only 12).
if [[ -f "$DORIS_DIR/bin/doris-welcome" && ! -e "$CURRENT_HOME/bin/doris-welcome" ]]; then
    ensure_dir "$CURRENT_HOME/bin"
    cp -a "$DORIS_DIR/bin/doris-welcome" "$CURRENT_HOME/bin/doris-welcome"
    chmod +x "$CURRENT_HOME/bin/doris-welcome" 2>/dev/null || true
    log "doris-welcome installed at ~/bin/doris-welcome (fallback; task 10 owns updates)."
fi

# ── 3. First-login autostart (armed until shown) ─────────────
AUTOSTART="$CURRENT_HOME/.config/openbox/autostart"
if [[ -f "$WELCOME_MARKER" ]]; then
    log "Welcome already shown - autostart not re-armed."
elif [[ -f "$AUTOSTART" ]] && ! grep -q "doris-welcome" "$AUTOSTART"; then
    backup_file "$AUTOSTART"
    cat >> "$AUTOSTART" <<EOF

# doris first-login welcome (shows once, then self-disables).
(sleep 10s && exec \$HOME/bin/doris-welcome) &
EOF
    log "Welcome autostart entry added."
fi

# ── 4. Reminder that the welcome carries credentials nags ────
log "The welcome screen lists the one-time credential tasks (pianobar,"
log "weather, keepassxc, claws-mail, filezilla)."

own_as_user "$USER_STATE_DIR" "$CURRENT_HOME/bin/doris-welcome" \
            "$CURRENT_HOME/.config/systemd/user" "$AUTOSTART"

log "Welcome + timers complete."
exit 0
