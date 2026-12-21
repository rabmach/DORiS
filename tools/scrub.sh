#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - 2026
# scrub.sh - strip usernames, keys, and runtime junk from the kit.
#
#   usage: cd ~/doris && ./tools/scrub.sh
#
# * replaces /home/<username> with /home/$USER in config files
# * gates known secrets (weather OWM key, pianobar creds, nextdns ids): a
#   real one stops the scrub - you remove it, rotate it, scrub again
# * catch-all advisory scan warns (doesn't stop) on private-key markers and
#   token=/api_key=/secret= assignments anywhere else in the kit
# * drops runtime-only dirs/files (cache, logs, ctl sockets, *.gpg leftovers)
# * refuses to run while a working tree matches a git repo (protects remotes)
#
# Always eyeball `git diff --stat` afterwards; it is a heuristic, not a proof.
set -euo pipefail

DORIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DORIS_DIR"

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "!! You are inside a git repo ($(git rev-parse --show-toplevel))."
    echo "   scrub.sh is meant for a scratch checkout. Copy the kit to /tmp,"
    echo "   scrub there, review, and only then copy back."
    exit 1
fi

echo "== scrubbing $DORIS_DIR =="

# ---- 1. usernames / absolute home paths ----------------------
# tokenize anything that points at a real login home
for home in /home/*; do
    [[ -d "$home" ]] || continue
    u="${home##*/}"
    # don't clobber generic-looking names or our own tokens
    case "$u" in $USER|homer|john|damo|snortmerd|bk) ;; *) continue ;; esac
    # note: `|| true` guards the pipefail+set -e trap when grep matches nothing
    grep -rlF "$home" config home bin local Pictures 2>/dev/null | while read -r f; do
        case "$f" in
            *.png|*.jpg|*.jpeg|*.gif|*.xpm|*.svg|*.gz|*.zip|*.woff2|*.ttf) continue ;;
        esac
        sed -i "s|$home|/home/\$USER|g" "$f"
        echo "  tokenized $f"
    done || true
done

# ---- 1b. hostname/email leaks ---------------------------------
# hostnames change between installs; scrub <user>@<hostname> back to the
# $HOSTNAME token so capture→scrub→commit never ships a baked hostname.
# Known hostnames are the current one plus past installs (debola, doris).
for u in $USER homer john damo snortmerd bk; do
    for h in "$(hostname)" debola doris; do
        [[ -n "$h" ]] || continue
        grep -rlE "${u}@${h}\b" config home bin local Pictures 2>/dev/null | while read -r f; do
            case "$f" in
                *.png|*.jpg|*.jpeg|*.gif|*.xpm|*.svg|*.gz|*.zip|*.woff2|*.ttf) continue ;;
            esac
            sed -i "s|${u}@${h}\b|\$USER@\$HOSTNAME|g" "$f"
            echo "  tokenized hostname $f"
        done || true
    done
done

# ---- 2. secrets ----------------------------------------------
# A real credential stops the scrub - loudly. The old code "zeroed" keys
# with a sed that replaced the placeholder with itself (a no-op; found
# 2026-10-12): a scrub that claims to clean secrets it never checks is a
# locked door with no note. Nothing here auto-rewrites - what ships is
# what you reviewed. Remove the secret by hand, rotate what it unlocks,
# then scrub again.
LEAKS=0
leak() {
    echo "!! SECRET: $*"
    LEAKS=$((LEAKS + 1))
}

# weather: bin/weather.sh reads its OpenWeatherMap key from this file
if [[ -f config/weather_sh.rc ]] && ! grep -qx 'YOUR_OWM_API_KEY' config/weather_sh.rc; then
    leak "config/weather_sh.rc carries a real OpenWeatherMap key (expected the YOUR_OWM_API_KEY line). Zero it by hand and rotate it."
fi

# pianobar: user must be the placeholder; password stays commented
if [[ -f config/pianobar/config ]]; then
    while IFS= read -r line; do
        leak "config/pianobar/config: $line (expected 'user = YOUR_PANDORA_USER')."
    done < <(grep -E '^ *user *=' config/pianobar/config 2>/dev/null | grep -Ev '^ *user *= *YOUR_PANDORA_USER *$')
    while IFS= read -r line; do
        leak "config/pianobar/config has an uncommented password line (comment it - password_command exists for this)."
    done < <(grep -E '^ *password *=' config/pianobar/config 2>/dev/null)
fi

# nextdns: the bare DoH hostname is fine; a personal config id rides the path
while IFS= read -r hit; do
    leak "nextdns configuration id: $hit"
done < <(grep -rInE 'nextdns\.io/[A-Za-z0-9]{3,}' config home bin local Pictures 2>/dev/null)

# catch-all: heuristic scan for shapes we didn't enumerate above. Advisory
# only - review each hit by hand; new secrets can land anywhere in the kit.
WARNINGS=0
advisory() {
    echo "?? CHECK: $*"
    WARNINGS=$((WARNINGS + 1))
}
while IFS= read -r hit; do
    advisory "possible private key: $hit"
done < <(grep -rInE --exclude-dir=.git --exclude-dir=backups --exclude='*.log' --exclude='*.bak-*' --exclude='scrub.sh' 'BEGIN [A-Z0-9 ]*PRIVATE KEY' . 2>/dev/null || true)
while IFS= read -r hit; do
    advisory "possible token/credential assignment: $hit"
done < <(grep -rInE --exclude-dir=.git --exclude-dir=backups --exclude='*.log' --exclude='*.bak-*' --exclude='scrub.sh' '(^|[^[:alnum:]_])(token|api[_-]?key|secret)[[:space:]]*=' . 2>/dev/null || true)

if [[ "$LEAKS" -gt 0 ]]; then
    echo "!! $LEAKS real credential(s) found - secrets are never auto-cleaned."
    echo "   Remove them by hand, rotate what they unlock, then scrub again."
    exit 1
fi
echo "  ok: no real credentials found (weather, pianobar, nextdns)."
if [[ "$WARNINGS" -gt 0 ]]; then
    echo "?? $WARNINGS catch-all hit(s) above - review by hand (advisory, not blocking)."
else
    echo "  ok: catch-all credential scan found nothing."
fi

# ---- 3. runtime junk -----------------------------------------
find config bin home local Pictures -type d \( \
    -name cache -o -name '__pycache__' -o -name '.thumbnails' \
    -o -name 'CachedData' -o -name 'backup' \) -prune -exec rm -rf {} + 2>/dev/null || true
find config home -type f \( \
    -name '*.log' -o -name '*.browsah-*' -o -name 'session.lock' \
    -o -name '*.ctl' -o -name 'ctl' -o -name 'history' -o -name '*.rec' \) \
    -delete 2>/dev/null || true

# pianobar runtime state files
rm -f config/pianobar/ctl config/pianobar/downloaddir config/pianobar/downloadname \
      config/pianobar/durationstation config/pianobar/isplaying config/pianobar/nowplaying \
      config/pianobar/pandora.jpg config/pianobar/state config/pianobar/stationlist \
      "config/pianobar/pandora stations with station ID" 2>/dev/null || true

# keep the audacious config file where the app expects it
[[ -f config/audacious-config ]] && { mkdir -p config/audacious; mv config/audacious-config config/audacious/config; }

echo "== scrub done. review the diff before committing =="
