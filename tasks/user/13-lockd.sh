#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
# 13 - lockd wiring. The lockd script itself ships in DORiS bin/ (restored to
#     ~/bin by task 10); this task wires the desktop integration for the
#     current user: Thunar custom actions, the *.age mime type, the desktop
#     entries (menu launcher + double-click unlock handler) and the
#     Ctrl+Alt+E keybind. Initialized once per lockd script hash: after a
#     successful selftest + wiring, rerunning user-setup exits with no action
#     (no selftest, update-age fetch, crontab, mime, or notification churn).
#     A changed bin/lockd after a pull re-verifies/rewires once.
#     Key birth is NOT done here - it happens on the user's first `lockd`
#     run, so the passphrase is theirs alone.

set -Euo pipefail
export DORIS_DIR="${DORIS_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
source "$DORIS_DIR/lib.sh"

header "LOCKD - one-word encryption (age underneath)"

announce "THE LOCK" "lockd gets wired in: right-click encrypt, double-click unlock, Ctrl+Alt+E. The script proves itself before any wiring (its own selftest, hard stop on fail), and the key is never born here - it happens on your first run, so the passphrase is yours alone. Legacy-key warnings show the way to a new post-quantum key; one-off passphrases get an encrypted Desktop backup."
LOCKD_BIN="$CURRENT_HOME/bin/lockd"

if [[ ! -x "$LOCKD_BIN" ]]; then
    log "lockd not found at $LOCKD_BIN - skipped (task 10 restores it)"
    exit 0
fi

# ── shared crontab helper + wiring-complete check ───────────
LOCKD_CRON_BEGIN="# >>> lockd update checks >>>"
LOCKD_CRON_END="# <<< lockd update checks <<<"
lockd_crontab() {
    if [[ -n "${DORIS_TEST_CRONTAB:-}" ]]; then
        "$DORIS_TEST_CRONTAB" "$@"
    elif [[ "$(id -u)" -eq 0 ]]; then
        runuser -u "$CURRENT_USER" -- crontab "$@"
    else
        crontab "$@"
    fi
}

LOCKD_MANAGED_AGE="$CURRENT_HOME/.local/share/lockd/age/current/bin/age"
LOCKD_MIME_DIR="$CURRENT_HOME/.local/share/mime/packages"
LOCKD_APP_DIR="$CURRENT_HOME/.local/share/applications"
LOCKD_UCA="$CURRENT_HOME/.config/Thunar/uca.xml"
LOCKD_RC="$CURRENT_HOME/.config/openbox/rc.xml"
LOCKD_VERIFY_STAMP="$DORIS_USER_STATE/lockd-verified"
LOCKD_SUM="$(sha256sum "$LOCKD_BIN" | awk '{print $1}')"

lockd_wiring_present() {
    [[ -f "$LOCKD_MIME_DIR/x-lockd.xml" && -f "$CURRENT_HOME/.local/share/mime/mime.cache" ]] || return 1
    [[ -x "$LOCKD_MANAGED_AGE" ]] || return 1
    [[ -f "$LOCKD_APP_DIR/lockd.desktop" && -f "$LOCKD_APP_DIR/lockd-decrypt.desktop" ]] || return 1
    [[ -f "$LOCKD_UCA" ]] || return 1
    grep -qF '<name>lockd: encrypt (age)</name>' "$LOCKD_UCA" || return 1
    grep -qF '<name>lockd: decrypt</name>' "$LOCKD_UCA" || return 1
    grep -qF '<name>lockd: shred (secure wipe)</name>' "$LOCKD_UCA" || return 1
    [[ -f "$LOCKD_RC" ]] && grep -q 'key="C-A-e"' "$LOCKD_RC" || return 1
    [[ -n "${DORIS_TEST_CRONTAB:-}" ]] || command -v crontab >/dev/null 2>&1 || return 1
    lockd_crontab -l 2>/dev/null | grep -qF "$LOCKD_CRON_BEGIN"
}

write_lockd_stamp() {
    ensure_dir "$DORIS_USER_STATE"
    printf '%s\n' "$LOCKD_SUM" > "$LOCKD_VERIFY_STAMP"
    own_as_user "$LOCKD_VERIFY_STAMP"
}

# Already verified + wired for this exact lockd script: true no-op on reruns.
if [[ -f "$LOCKD_VERIFY_STAMP" ]]; then
    if [[ "$(cat "$LOCKD_VERIFY_STAMP" 2>/dev/null)" == "$LOCKD_SUM" ]]; then
        log "lockd already verified and wired for this script - no action."
        exit 0
    fi
elif lockd_wiring_present; then
    # One-time migration from a pre-stamp install: record state, do nothing.
    write_lockd_stamp
    log "lockd wiring already present - recorded verified state, no action."
    exit 0
fi

# ── sanity: verify this lockd binary once, not on every pull ─
if "$LOCKD_BIN" --selftest >/dev/null 2>&1; then
    log "lockd selftest: PASS"
else
    log "WARN: lockd selftest failed - wiring skipped"
    exit 0
fi

# ── managed upstream age: install when this binary is first verified ──
log "ensuring managed upstream age (verified fetch; system age remains fallback)..."
if LOCKD_QUIET_UPDATE_SUCCESS=1 env -u DISPLAY -u WAYLAND_DISPLAY "$LOCKD_BIN" --update-age; then
    log "managed age ready: $("$LOCKD_BIN" --print-age 2>/dev/null || echo unknown)"
else
    warn "lockd managed age not installed/updated - system age remains; run 'lockd --update-age' when online."
fi

# ── weekly age-update checks (idempotent marker block) ──────
# Monday + Thursday 09:00 local, matching lockd's published schedule, with
# desktop context and LOCKD_SCHEDULED=1 so snooze works. Preserves every
# user crontab line outside our markers; re-runs are no-ops.
install_lockd_cron() {
    local existing stripped block new runtime uid
    if ! command -v crontab >/dev/null 2>&1; then
        warn "crontab not found - lockd weekly update checks not scheduled."
        return 0
    fi
    uid=$(id -u "$CURRENT_USER" 2>/dev/null || id -u)
    runtime="${XDG_RUNTIME_DIR:-/run/user/$uid}"
    existing=$(lockd_crontab -l 2>/dev/null || true)
    stripped=""
    if [[ -n "$existing" ]]; then
        stripped=$(printf '%s\n' "$existing" | awk -v b="$LOCKD_CRON_BEGIN" -v e="$LOCKD_CRON_END" '
            $0 == b { skip=1; next }
            $0 == e { skip=0; next }
            !skip { print }
        ')
    fi
    printf -v block '%s\n0 9 * * 1 LOCKD_SCHEDULED=1 DISPLAY=:0 XDG_RUNTIME_DIR=%s DBUS_SESSION_BUS_ADDRESS=unix:path=%s/bus %s --check-age\n0 9 * * 4 LOCKD_SCHEDULED=1 DISPLAY=:0 XDG_RUNTIME_DIR=%s DBUS_SESSION_BUS_ADDRESS=unix:path=%s/bus %s --check-age\n%s' \
        "$LOCKD_CRON_BEGIN" "$runtime" "$runtime" "$LOCKD_BIN" "$runtime" "$runtime" "$LOCKD_BIN" "$LOCKD_CRON_END"
    if [[ -n "$stripped" ]]; then
        printf -v new '%s\n%s' "$stripped" "$block"
    else
        new="$block"
    fi
    if [[ "$new" == "$existing" ]]; then
        log "update-check crontab already present - left alone."
    elif printf '%s\n' "$new" | lockd_crontab - 2>/dev/null; then
        log "update-check crontab installed (Monday + Thursday 09:00 local)."
    else
        warn "update-check crontab install failed (non-fatal)."
    fi
}
install_lockd_cron

# ── *.age mime type ─────────────────────────────────────────
MIME_DIR="$CURRENT_HOME/.local/share/mime/packages"
APP_DIR="$CURRENT_HOME/.local/share/applications"
ensure_dir "$MIME_DIR"
ensure_dir "$APP_DIR"
MIME_CHANGED=false

if [[ ! -f "$MIME_DIR/x-lockd.xml" ]]; then
    cat > "$MIME_DIR/x-lockd.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="application/x-age">
    <comment>age-encrypted file (lockd)</comment>
    <glob pattern="*.age"/>
  </mime-type>
</mime-info>
EOF
    log "mime type registered: application/x-age"
    MIME_CHANGED=true
else
    log "mime type: already present"
fi

# ── desktop entries: launcher + double-click unlock handler ─
if [[ ! -f "$APP_DIR/lockd.desktop" ]]; then
    cat > "$APP_DIR/lockd.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=lockd
Comment=Encrypt files and directories - one word, password, done
Exec=$LOCKD_BIN
Icon=channel-secure
Terminal=false
Categories=Utility;Security;FileManager;
EOF
    log "desktop launcher: lockd.desktop"
else
    log "desktop launcher: already present"
fi

if [[ ! -f "$APP_DIR/lockd-decrypt.desktop" ]]; then
    cat > "$APP_DIR/lockd-decrypt.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=lockd: unlock
Comment=Decrypt an age-encrypted file with your default key
Exec=$LOCKD_BIN -d --open %f
Icon=channel-secure
Terminal=false
MimeType=application/x-age;
EOF
    log "desktop handler: lockd-decrypt.desktop (*.age double-click)"
else
    log "desktop handler: already present"
fi

# regenerate the user mime database only when needed (and only if missing)
if [[ "$MIME_CHANGED" == true || ! -f "$CURRENT_HOME/.local/share/mime/mime.cache" ]]; then
    if command -v update-mime-database >/dev/null; then
        update-mime-database "$CURRENT_HOME/.local/share/mime" >/dev/null 2>&1 || true
    fi
fi

# ── Thunar custom actions (encrypt / decrypt / shred) ───────
UCA="$CURRENT_HOME/.config/Thunar/uca.xml"
if [[ -f "$UCA" ]]; then
    if grep -qF '<name>lockd: encrypt (age)</name>' "$UCA" &&
       grep -qF '<name>lockd: decrypt</name>' "$UCA" &&
       grep -qF '<name>lockd: shred (secure wipe)</name>' "$UCA"; then
        log "thunar actions: already present ($(grep -cF '<name>lockd:' "$UCA") lockd entries)"
    else
    cp -f "$UCA" "$UCA.bak-lockd" 2>/dev/null || true
    python3 - "$UCA" "$LOCKD_BIN" <<'PYEOF'
import sys
p, lockd = sys.argv[1], sys.argv[2]
s = open(p).read()
added = 0

ACTIONS = [
    ("lockd: encrypt (age)",
     f'''<action>
	<icon>channel-secure</icon>
	<name>lockd: encrypt (age)</name>
	<submenu>Scripts/Encryption</submenu>
	<command>{lockd} %F</command>
	<description>one-word encryption: password, pick, verify, wipe (or --keep)</description>
	<patterns>*</patterns>
	<directories/>
	<audio-files/>
	<image-files/>
	<other-files/>
	<text-files/>
	<video-files/>
</action>'''),
    ("lockd: decrypt",
     f'''<action>
	<icon>channel-secure</icon>
	<name>lockd: decrypt</name>
	<submenu>Scripts/Encryption</submenu>
	<command>{lockd} -d --open %F</command>
	<description>unlock .age files with the default key</description>
	<patterns>*.age</patterns>
	<other-files/>
	<text-files/>
	<video-files/>
</action>'''),
    ("lockd: shred (secure wipe)",
     f'''<action>
	<icon>edit-delete-shred</icon>
	<name>lockd: shred (secure wipe)</name>
	<command>{lockd} --shred %F</command>
	<description>secure-wipe files - gone means gone</description>
	<patterns>*</patterns>
	<directories/>
	<audio-files/>
	<image-files/>
	<other-files/>
	<text-files/>
	<video-files/>
</action>'''),
]

for name, block in ACTIONS:
    if f"<name>{name}</name>" in s:
        continue
    if "<name>Encrypt with keys</name>" in s:
        # insert before the first Encryption-family action's opening tag
        i = s.index("<action>", s.index("<name>Encrypt with keys</name>") - 400)
        s = s[:i] + block + "\n" + s[i:]
    else:
        # no Encryption family: insert before </actions>
        s = s.replace("</actions>", block + "\n</actions>", 1)
    added += 1

open(p, "w").write(s)
print(f"added: {added}")
PYEOF
    ADDED=$(python3 - "$UCA" <<'PYEOF'
import sys
print(sum(1 for _ in [l for l in open(sys.argv[1]) if "<name>lockd:" in l]))
PYEOF
)
    if xmllint --noout "$UCA" 2>/dev/null; then
        log "thunar actions: OK ($ADDED lockd entries)"
    else
        log "WARN: uca.xml broke - restoring backup"
        cp -f "$UCA.bak-lockd" "$UCA"
    fi
    fi
else
    log "no Thunar uca.xml - thunar actions skipped"
fi

# ── keybind: Ctrl+Alt+E -> quick-lock ───────────────────────
RC="$CURRENT_HOME/.config/openbox/rc.xml"
if [[ -f "$RC" ]]; then
    if grep -q 'key="C-A-e"' "$RC"; then
        log "keybind: C-A-e already bound - untouched"
    else
        cp -f "$RC" "$RC.bak-lockd" 2>/dev/null || true
        python3 - "$RC" "$LOCKD_BIN" <<'PYEOF'
import sys
p, lockd = sys.argv[1], sys.argv[2]
s = open(p).read()
block = ('    <keybind key="C-A-e">\n'
         '      <action name="Execute">\n'
         f'        <execute>{lockd}</execute>\n'
         '      </action>\n'
         '    </keybind>\n')
assert "  </keyboard>" in s, "no </keyboard> in rc.xml"
s = s.replace("  </keyboard>", block + "  </keyboard>", 1)
open(p, "w").write(s)
print("keybind inserted")
PYEOF
        if xmllint --noout "$RC" 2>/dev/null; then
            log "keybind: Ctrl+Alt+E -> lockd"
        else
            log "WARN: rc.xml broke - restoring backup"
            cp -f "$RC.bak-lockd" "$RC"
        fi
    fi
else
    log "no openbox rc.xml - keybind skipped"
fi

# ── ownership + final verify ────────────────────────────────
chown -R "$CURRENT_USER":"$CURRENT_USER" \
    "$CURRENT_HOME/.local/share/mime" \
    "$CURRENT_HOME/.local/share/applications" \
    "$CURRENT_HOME/.config/Thunar" 2>/dev/null || true
[[ -f "$RC" ]] && chown "$CURRENT_USER":"$CURRENT_USER" "$RC" 2>/dev/null || true
[[ -f "$RC.bak-lockd" ]] && chown "$CURRENT_USER":"$CURRENT_USER" "$RC.bak-lockd" 2>/dev/null || true
[[ -f "$UCA" ]] && chown "$CURRENT_USER":"$CURRENT_USER" "$UCA" "$UCA.bak-lockd" 2>/dev/null || true
write_lockd_stamp

log "lockd ready: terminal 'lockd', right-click in Thunar, menu entry, Ctrl+Alt+E."
log "  originals are wiped after byte-verification (announced rule; --keep opts out)."
log "  your key is born on your first run - the passphrase is yours alone."
log "  lockd v1.2: legacy-key replacement, managed age checks, encrypted one-off receipt backup."
log "  weekly age-update checks: Monday + Thursday 09:00 local (marker block in crontab)."
