#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
### selftest.sh - validate the DORiS kit before you trust a restore to it.
###
###   ./tools/selftest.sh           # full output
###   ./tools/selftest.sh --quiet   # ok-lines silenced; [HARD]/[WARN] still print
###
### Exit codes:
###   0  kit is sound
###   1  HARD failures (do not restore)
###   2  warnings only (restore, but fix when you get a chance)
###
### Checks (hard unless noted):
###   * every shell script in the kit parses (bash -n)
###   * task 10 manifest sync preserves local edits and skips unchanged files
###   * task 12 keeps welcome show-once and does not clobber doris-welcome
###   * no hardcoded login-home paths (/home/<name>) - kit must be tokenized
###     ($var/home is allowed: anchored to a runtime variable, not baked)
###   * no ~/.local/share/icons|themes references in config/ (system-wide now)
###   * every icon referenced by menu.xml exists under local/share/icons
###   * the GTK theme/icon names in settings resolve under local/share
###   * the openbox theme in rc.xml and geany's color_scheme resolve in the kit
###   * home/films.txt present, package lists parse, hardening intact
###   * the scripts copy loop carries its dotfile pattern (BUG-017:
###     a bare glob * silently skips dot-names)
set -Euo pipefail

DORIS_DIR="${DORIS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$DORIS_DIR"

QUIET=false
[[ "${1:-}" == "--quiet" ]] && QUIET=true

HARD=0
WARN=0
say() { $QUIET || echo "$*"; }
# A gate that hides its reason is a locked door with no note: [HARD]/[WARN]
# print even in --quiet. "fix the error" without the error is not a message.
hard() { echo "  [HARD] $*"; HARD=$((HARD + 1)); }
soft() { echo "  [WARN] $*"; WARN=$((WARN + 1)); }

say "== DORiS kit self-test =="

# ── 0. kit structure ─────────────────────────────────────────
for d in config bin home local/share/icons local/share/themes local/share/fonts local/share/scripts \
         Pictures hardening packages tools tasks/system tasks/user; do
    [[ -d "$d" ]] || hard "missing directory: $d"
done
[[ -f restore.sh ]] || hard "missing restore.sh"
[[ -f user-setup.sh ]] || hard "missing user-setup.sh"
[[ -f lib.sh ]] || hard "missing lib.sh"
[[ -x restore.sh ]] || soft "restore.sh not executable"
[[ -x user-setup.sh ]] || soft "user-setup.sh not executable"

# ── 1. shell syntax on every script in the kit ───────────────
# Shell scripts = .sh files or any file whose FIRST LINE is a bash/sh
# shebang (covers extensionless scripts at the top level of bin/,
# while skipping ELF binaries, python, perl, and plain data files).
while IFS= read -r -d '' f; do
    case "$f" in
        *.sh) ;;
        *) case "$(file -b --mime-type "$f" 2>/dev/null)" in
               text/*|application/x-shellscript|inode/x-empty) ;;
               *) continue ;;   # skip binaries (ELF, xcf, ...)
           esac
           case "$(head -n 1 "$f" 2>/dev/null)" in
               '#!'*bash*|'#!/'*'/sh'*) ;;
               *) continue ;;
           esac ;;
    esac
    if ! bash -n "$f" 2>/dev/null; then
        hard "syntax error in: $f"
    fi
done < <(find bin tasks tools config -type f -print0 2>/dev/null)

# ── 2. no hardcoded login homes (only the $USER token) ───────
while IFS= read -r -d '' f; do
    case "$f" in
        *.png|*.jpg|*.jpeg|*.gif|*.xpm|*.svg|*.gz|*.zip|*.woff2|*.ttf|*.iso) continue ;;
    esac
    # any /home/name where name is not literally $USER
    if grep -qE '/home/[A-Za-z0-9_]+[^$]' "$f" 2>/dev/null \
       && ! grep -q '/home/\$USER' "$f" 2>/dev/null; then
        # tokenized files legitimately contain /home/$USER; flag only real names
        # $var/home/... is anchored to a runtime variable, dynamic by definition
        # (vendored lockd's own selftest builds a throwaway tree at $t/home/
        # Desktop) - extract that form separately so it can be skipped
        while IFS= read -r hit; do
            [[ "$hit" == "\$"* ]] && continue   # $var/home/... - dynamic, fine
            [[ "$hit" == *"/home/\$USER"* ]] && continue
            case "$hit" in *'/home/'*'$'*) continue ;; esac   # $VAR style
            hard "hardcoded home path in $f: $hit"
        done < <(grep -oE '\$[A-Za-z_][A-Za-z0-9_]*/home/[A-Za-z0-9_]+|/home/[A-Za-z0-9_]+' "$f" 2>/dev/null | sort -u)
    fi
done < <(find config home bin -type f -print0 2>/dev/null)

# ── 3. config must not point at user-local icon/theme dirs ───
if grep -rqlE "local/share/icons|local/share/themes" config 2>/dev/null; then
    hard "config/ still references ~/.local/share icons/themes (system-wide now)"
fi

# ── 4. every icon referenced by menu.xml must exist in the kit ──
if [[ -f config/openbox/menu.xml ]]; then
    while IFS= read -r icon; do
        # /usr/share/icons/<name>/<path>  ->  local/share/icons/<name>/<path>
        rel="${icon#/usr/share/icons/}"
        if [[ ! -f "local/share/icons/$rel" ]]; then
            hard "menu.xml references missing icon: $icon"
        fi
    done < <(grep -oE 'icon="[^"]+"' config/openbox/menu.xml | sed -E 's/icon="([^"]+)"/\1/' | sort -u)
fi

# ── 5. GTK theme/icon names resolve in the kit ───────────────
if [[ -f config/gtk-3.0/settings.ini ]]; then
    for name in $(grep -E '^(gtk-theme-name|gtk-icon-theme-name|gtk-cursor-theme-name)=' config/gtk-3.0/settings.ini | cut -d= -f2); do
        if [[ -d "local/share/themes/$name" ]] || [[ -d "local/share/icons/$name" ]] || [[ -d "local/share/icons/default" ]]; then
            :
        else
            soft "gtk setting references '$name' not found in kit assets (may come from a package)"
        fi
    done
fi

# ── 5b. the openbox theme in rc.xml must resolve in the kit ──
if [[ -f config/openbox/rc.xml ]]; then
    ob_theme=$(sed -n '/<theme>/,/<\/theme>/p' config/openbox/rc.xml \
        | grep -m1 -oE '<name>[^<]+</name>' | sed -E 's|</?name>||g')
    if [[ -z "$ob_theme" ]]; then
        hard "rc.xml names no openbox theme"
    elif [[ ! -d "local/share/themes/$ob_theme" ]]; then
        hard "rc.xml theme '$ob_theme' not vendored under local/share/themes"
    fi
fi

# ── 5c. geany's color_scheme must resolve in the kit ─────────
if [[ -f config/geany/geany.conf ]]; then
    scheme=$(grep -oP '^color_scheme=\K.*' config/geany/geany.conf 2>/dev/null)
    if [[ -z "$scheme" ]]; then
        soft "geany.conf sets no color_scheme"
    elif [[ ! -f "config/geany/colorschemes/$scheme" ]]; then
        hard "geany color_scheme '$scheme' missing from config/geany/colorschemes/"
    fi
fi

# ── 6. films.txt (a doris staple) ────────────────────────────
[[ -f home/films.txt ]] || hard "home/films.txt missing"
[[ -s home/films.txt ]] || soft "home/films.txt is empty"

# ── 7. package lists parse ───────────────────────────────────
for list in packages/core.list packages/extras.list; do
    [[ -f "$list" ]] || { soft "missing package list: $list"; continue; }
    bad=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        [[ -z "$line" ]] && continue
        pkg="${line//[[:space:]]/}"
        if [[ "$pkg" =~ [^a-zA-Z0-9+._-] ]]; then
            soft "$list: weird package token: $pkg"
            bad=1
        fi
    done < "$list"
    [[ "$bad" == 0 ]] && say "  ok: $list parses"
done

# ── 8. hardening intact ─────────────────────────────────────
[[ -f hardening/nftables/nftables.conf ]] || hard "hardening/nftables/nftables.conf missing"
[[ -f hardening/journald/journald.conf ]] || hard "hardening/journald/journald.conf missing"

# ── 9. bin scripts all executable-ready (checked after copy) ─
if [[ -d bin ]]; then
    while IFS= read -r -d '' f; do
        [[ -f "$f" ]] && [[ ! -x "$f" ]] && soft "bin script not executable in kit: $f"
    done < <(find bin -maxdepth 1 -type f -print0)
fi

# ── 10. the doc: every task speaks (announce calls) ──────────
# The restore narrates (lib.sh announce) and tools/gendoc.sh builds
# ~/what-it-is.md from the same lines. One source of truth. A task
# that can't speak can't teach - and the doc would drift from the
# restore. Gate: every task carries at least one well-formed announce
# call (two quoted args, no embedded double quotes - gendoc parses
# these lines verbatim).
[[ -f tools/gendoc.sh ]] || hard "tools/gendoc.sh missing (the doc can't be built)"
[[ -f docs/02-creed.md ]] || soft "docs/02-creed.md missing - the doc carries no why"
if grep -q '^announce()' lib.sh 2>/dev/null; then
    re='^[[:space:]]*announce "[^"]+" "[^"]+"$'
    spoke=0
    while IFS= read -r -d '' f; do
        if ! grep -qE '^[[:space:]]*announce "' "$f"; then
            hard "task never speaks (no announce call): $f"
            continue
        fi
        spoke=$((spoke + 1))
        while IFS= read -r line; do
            if ! [[ "$line" =~ $re ]]; then
                hard "malformed announce line in $f: $line"
            fi
        done < <(grep -E '^[[:space:]]*announce "' "$f")
    done < <(find tasks/system tasks/user -name '*.sh' -print0 | sort -z)
    [[ "$spoke" -gt 0 ]] && say "  ok: $spoke tasks speak"
else
    hard "lib.sh has no announce() - the doc's source is missing"
fi

# ── 11. the scripts copy loop must cover dotfiles (BUG-017) ───
# A glob's `*` never matches names starting with `.` - that IS what
# "hidden" means. Without the dual pattern, .common-functions.sh /
# .pkg-map.sh / .po never land on a fresh install and every category
# Thunar script dies sourcing its helper. Tripwire against someone
# "simplifying" the loop back to a bare *.
grep -qF 'sync_tree "$ASSET_SCRIPTS" "$CURRENT_HOME/.local/share/scripts"' tasks/user/10-config.sh \
    || hard "10-config.sh scripts sync lost its dotfile-safe tree sync (BUG-017)"
[[ -s local/share/scripts/.common-functions.sh ]] \
    || hard "kit is missing local/share/scripts/.common-functions.sh (every Thunar script sources it)"

# ── 11b. weather rc template must match the 5 positional fields ──
# bin/weather.sh and bin/forecast.sh read apiKey, location, degree unit,
# icons and colors by line position. A comment/blank header in the kit
# template shifted every field on fresh restores (BUG-018).
if [[ -f config/weather_sh.rc ]]; then
    w_lines=$(grep -vE '^[[:space:]]*(#|$)' config/weather_sh.rc || true)
    w_count=$(printf '%s\n' "$w_lines" | sed '/^$/d' | wc -l)
    w_first=$(printf '%s\n' "$w_lines" | sed -n '1p')
    [[ "$w_count" -eq 5 ]] \
        || hard "config/weather_sh.rc has $w_count positional fields, expected 5 (apiKey/location/degree/icons/colors)"
    [[ "$w_first" == "YOUR_OWM_API_KEY" ]] \
        || soft "config/weather_sh.rc first field is not YOUR_OWM_API_KEY placeholder"
fi

# ── 12. test-suite contracts in throwaway kit + HOME ─────────
run_kit_selftest() {
    local label="$1" script="$2"; shift 2
    if [[ ! -x "$script" ]]; then
        hard "$script missing or not executable"
        return
    fi
    if env "$@" "$script" >/dev/null 2>&1; then
        say "  ok: $label"
    else
        hard "$label failed (run env $* $script for details)"
    fi
}
run_kit_selftest "runtime selftest" tools/runtime-selftest.sh
run_kit_selftest "user restore selftest" tools/user-restore-selftest.sh

# ── 13. optional live-disc static checks ─────────────────────
if [[ -d live ]]; then
    if [[ -f live/tests/static.sh ]]; then
        if bash live/tests/static.sh >/dev/null 2>&1; then
            say "  ok: live static checks"
        else
            hard "live static checks failed (run live/tests/static.sh)"
        fi
    else
        hard "live/ present but live/tests/static.sh missing"
    fi
else
    say "  ok: live subtree absent (restore-only checkout)"
fi

# ── summary ──────────────────────────────────────────────────
say ""
say "  hard: $HARD   warn: $WARN"
if [[ "$HARD" -gt 0 ]]; then
    say "  -> DO NOT restore until the hard failures are fixed."
    exit 1
fi
if [[ "$WARN" -gt 0 ]]; then
    say "  -> restore-able, but the warnings are worth a look."
    exit 2
fi
say "  -> kit is sound. restore away."
exit 0
