#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
# 10 - Per-user config restoration (dotfiles, app configs, ~/bin, films.txt,
#      Thunar scripts, wallpapers). Manifest-backed: unchanged files are
#      skipped; kit changes update untouched files after backup; user-edited
#      files are left alone (warning when a kit change collides). Safe for
#      reruns and second users.

set -Euo pipefail
export DORIS_DIR="${DORIS_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
source "$DORIS_DIR/lib.sh"

header "PER-USER CONFIGURATION RESTORATION"

announce "YOUR DIGS" "Now it's yours: dotfiles, ~/bin, Thunar scripts, wallpapers, films.txt - restored into your home. Unchanged files are skipped, kit updates are backed up first, and your own edits are left alone. Anything that needs your name or this machine's gets stamped at copy time - nothing ships in here from someone else's box."
log "Restoring for $CURRENT_USER ($CURRENT_HOME)"

# ── Manifest-backed sync ─────────────────────────────────────
# Track what DORiS installed per user so reruns after `git pull`:
#   * skip untouched files whose kit copy is unchanged;
#   * update untouched files only when the kit copy changed;
#   * never overwrite a file the user edited (warn if kit also changed);
#   * install new kit files; leave removed kit files alone.
MANIFEST="$DORIS_USER_STATE/installed-files.tsv"
declare -A INSTALLED_HASH=()
declare -A INSTALLED_MODE=()
declare -A SYNC_SEEN=()
if [[ -f "$MANIFEST" ]]; then
    while IFS=$'\t' read -r rel hash mode; do
        [[ -n "$rel" && -n "$hash" ]] || continue
        INSTALLED_HASH["$rel"]="$hash"
        INSTALLED_MODE["$rel"]="${mode:-}"
    done < "$MANIFEST"
fi
SYNC_INSTALLED=0
SYNC_UPDATED=0
SYNC_SKIPPED=0
SYNC_LOCAL=0
SYNC_COMPLETE=false
MANIFEST_SAVED=false

file_hash() { sha256sum "$1" | awk '{print $1}'; }
file_mode() { stat -c '%a' "$1"; }

render_desired() { # src tmp bake_tokens
    local src="$1" tmp="$2" bake_tokens="$3"
    cp -a "$src" "$tmp"
    if [[ "$bake_tokens" == true ]]; then
        apply_tokens "$tmp" quiet
    fi
    chmod --reference="$src" "$tmp" 2>/dev/null || true
}

sync_file() { # src dest home-relative-rel bake_tokens
    local src="$1" dest="$2" rel="$3" bake_tokens="$4"
    local parent tmpdir tmp desired_hash desired_mode
    local current_hash current_mode recorded recorded_mode
    SYNC_SEEN["$rel"]=1
    parent="$(dirname "$dest")"
    mkdir -p "$parent"
    tmpdir="$(mktemp -d "$parent/.doris-sync.XXXXXX")"
    tmp="$tmpdir/file"
    render_desired "$src" "$tmp" "$bake_tokens"
    desired_hash="$(file_hash "$tmp")"
    desired_mode="$(file_mode "$tmp")"

    if [[ -e "$dest" ]]; then
        if [[ ! -f "$dest" ]]; then
            warn "  Not replacing non-file target: ~/$rel"
            rm -rf "$tmpdir"
            SYNC_LOCAL=$((SYNC_LOCAL + 1))
            return 0
        fi
        current_hash="$(file_hash "$dest")"
        current_mode="$(file_mode "$dest")"
        recorded="${INSTALLED_HASH[$rel]:-}"
        recorded_mode="${INSTALLED_MODE[$rel]:-}"

        # Previously preserved pre-manifest file: keep unless the user now matches the kit.
        if [[ "$recorded" == local:* ]]; then
            if [[ "$current_hash" == "$desired_hash" && "$current_mode" == "$desired_mode" ]]; then
                INSTALLED_HASH["$rel"]="$desired_hash"
                INSTALLED_MODE["$rel"]="$desired_mode"
                SYNC_SKIPPED=$((SYNC_SKIPPED + 1))
            else
                INSTALLED_HASH["$rel"]="local:$current_hash"
                INSTALLED_MODE["$rel"]="$current_mode"
                SYNC_LOCAL=$((SYNC_LOCAL + 1))
            fi
            rm -rf "$tmpdir"
            return 0
        fi

        # Untouched file DORiS installed: update only if hash or mode differs.
        if [[ -n "$recorded" && "$current_hash" == "$recorded" && ( -z "$recorded_mode" || "$current_mode" == "$recorded_mode" ) ]]; then
            if [[ "$current_hash" == "$desired_hash" && "$current_mode" == "$desired_mode" ]]; then
                rm -rf "$tmpdir"
                SYNC_SKIPPED=$((SYNC_SKIPPED + 1))
                return 0
            fi
            backup_file "$dest"
            mv -f "$tmp" "$dest"
            INSTALLED_HASH["$rel"]="$desired_hash"
            INSTALLED_MODE["$rel"]="$desired_mode"
            SYNC_UPDATED=$((SYNC_UPDATED + 1))
            rm -rf "$tmpdir"
            return 0
        fi

        # Existing file already matches the kit: adopt it as DORiS-installed.
        if [[ "$current_hash" == "$desired_hash" && "$current_mode" == "$desired_mode" ]]; then
            INSTALLED_HASH["$rel"]="$desired_hash"
            INSTALLED_MODE["$rel"]="$desired_mode"
            rm -rf "$tmpdir"
            SYNC_SKIPPED=$((SYNC_SKIPPED + 1))
            return 0
        fi

        # User-modified or pre-manifest unknown: never overwrite.
        if [[ -n "$recorded" ]]; then
            if [[ "$desired_hash" != "$recorded" || ( -n "$recorded_mode" && "$desired_mode" != "$recorded_mode" ) ]]; then
                warn "  Locally modified - left alone (kit also changed): ~/$rel"
            fi
        else
            warn "  Existing file differs from kit - kept as local: ~/$rel"
            INSTALLED_HASH["$rel"]="local:$current_hash"
            INSTALLED_MODE["$rel"]="$current_mode"
        fi
        rm -rf "$tmpdir"
        SYNC_LOCAL=$((SYNC_LOCAL + 1))
        return 0
    fi

    mv -f "$tmp" "$dest"
    INSTALLED_HASH["$rel"]="$desired_hash"
    INSTALLED_MODE["$rel"]="$desired_mode"
    SYNC_INSTALLED=$((SYNC_INSTALLED + 1))
    rm -rf "$tmpdir"
}

sync_tree() { # src_root dest_root bake_tokens
    local src_root="$1" dest_root="$2" bake_tokens="$3"
    local src rel dest_path home_rel
    mkdir -p "$dest_root"
    while IFS= read -r -d '' src; do
        rel="${src#"$src_root"/}"
        dest_path="$dest_root/$rel"
        home_rel="${dest_path#"$CURRENT_HOME"/}"
        sync_file "$src" "$dest_path" "$home_rel" "$bake_tokens"
    done < <(find "$src_root" -type f -print0 | sort -z)
}

save_manifest() {
    [[ "$MANIFEST_SAVED" == true ]] && return 0
    if (( SYNC_INSTALLED + SYNC_UPDATED + SYNC_SKIPPED + SYNC_LOCAL == 0 )) &&
       [[ ! -f "$MANIFEST" ]]; then
        return 0
    fi
    ensure_dir "$DORIS_USER_STATE"
    local tmp="${MANIFEST}.tmp.$$" rel hash mode
    local -a rels=()
    if [[ "$SYNC_COMPLETE" == true ]]; then
        (( ${#SYNC_SEEN[@]} )) && rels=("${!SYNC_SEEN[@]}")
    else
        (( ${#INSTALLED_HASH[@]} )) && rels=("${!INSTALLED_HASH[@]}")
    fi
    {
        for rel in "${rels[@]}"; do
            hash="${INSTALLED_HASH[$rel]:-}"
            [[ -n "$hash" ]] || continue
            mode="${INSTALLED_MODE[$rel]:-}"
            printf '%s\t%s\t%s\n' "$rel" "$hash" "$mode"
        done
    } | sort > "$tmp"
    if ! cmp -s "$tmp" "$MANIFEST" 2>/dev/null; then
        mv -f "$tmp" "$MANIFEST"
    else
        rm -f "$tmp"
    fi
    MANIFEST_SAVED=true
    log "  Files: $SYNC_INSTALLED installed, $SYNC_UPDATED updated, $SYNC_SKIPPED unchanged, $SYNC_LOCAL locally modified/preserved"
}
trap 'save_manifest || true' EXIT

# ── ~/.config/ ──────────────────────────────────────────────
if [[ -d "$DORIS_DIR/config" ]]; then
    log "Restoring ~/.config/ from doris/config/..."
    sync_tree "$DORIS_DIR/config" "$CURRENT_HOME/.config" true
fi

# ── ~/bin/ ──────────────────────────────────────────────────
if [[ -d "$DORIS_DIR/bin" ]]; then
    log "Restoring ~/bin/ from doris/bin/..."
    sync_tree "$DORIS_DIR/bin" "$CURRENT_HOME/bin" false
    log "  ~/bin/ restored (kit permissions preserved)."
fi

# ── ~/.local/share/scripts/ (Thunar custom-action scripts) ──
# BUG-017: dotfiles (.common-functions.sh, .pkg-map.sh, .po/) must land too.
# find -print0 includes hidden names, so no glob can accidentally skip them.
if [[ -d "$ASSET_SCRIPTS" ]]; then
    announce "BUILT ON GIANTS" "Your right-click menu is a mix of DORiS's own handiness and the nautilus-scripts collection from https://github.com/cfgnunes/nautilus-scripts - carried inside the kit so a restore needs no network. DORiS is built on the shoulders of giants and we never hide from that: we sing the praises of the ecosystem. It is a snapshot in time; upstream improves it now and then."
    log "Restoring ~/.local/share/scripts/ ..."
    sync_tree "$ASSET_SCRIPTS" "$CURRENT_HOME/.local/share/scripts" false
    log "  ~/.local/share/scripts/ restored (kit permissions preserved)."
    # Delivery receipt: errexit means reaching here = every cp -a landed.
    # Heart check covers the one hole errexit cannot see - a kit that
    # shipped without its own helper.
    if [[ -s "$CURRENT_HOME/.local/share/scripts/.common-functions.sh" ]]; then
        log "  Whole collection in place: $(find "$ASSET_SCRIPTS" -mindepth 1 -maxdepth 1 | wc -l) entries, helpers included."
    else
        warn "  .common-functions.sh did not land - right-click actions will not run."
    fi
fi

# ── Hidden dotfiles + regular home files from home/ ─────────
if [[ -d "$DORIS_DIR/home" ]]; then
    log "Restoring files from doris/home/ (dotfiles, films.txt, xinitrc)..."
    sync_tree "$DORIS_DIR/home" "$CURRENT_HOME" false
    log "  Home files restored."
fi

# films.txt is a doris staple and easy to forget - make sure it is there.
if [[ -f "$CURRENT_HOME/films.txt" ]]; then
    log "  ~/films.txt present ($(wc -l < "$CURRENT_HOME/films.txt") lines)."
else
    warn "  ~/films.txt missing after restore - copy it from the kit:"
    warn "    cp $DORIS_DIR/home/films.txt ~/films.txt"
fi

# ── Pictures/ (wallpapers) ──────────────────────────────────
if [[ -d "$DORIS_DIR/Pictures" ]]; then
    log "Restoring Pictures/ ..."
    sync_tree "$DORIS_DIR/Pictures" "$CURRENT_HOME/Pictures" false
fi
SYNC_COMPLETE=true
save_manifest

# ── Create XDG user dirs (first run only) ───────────────────
command -v xdg-user-dirs-update &>/dev/null && xdg-user-dirs-update 2>/dev/null || true

# ── File-manager default (thunar owns x-file-manager + inode/directory) ─
# BUG-007: the SYSTEM-wide x-file-manager alternative is set by task 04
# (root). Here we only set the per-user inode/directory handler - no sudo, so
# a plain ./user-setup.sh works without a password prompt. Failures log.
# (2026-10-17): capture the user's previous inode/directory handler before
# overwriting, into ${BACKUP_DIR}/system/, so the pre-restore value stays
# on record with the run's backups.
if command -v thunar >/dev/null 2>&1; then
    current_handler=""
    if [[ "$(id -u)" -eq 0 ]]; then
        current_handler="$(runuser -u "$CURRENT_USER" -- xdg-mime query default inode/directory 2>/dev/null || true)"
    else
        current_handler="$(xdg-mime query default inode/directory 2>/dev/null || true)"
    fi
    if [[ "$current_handler" == "thunar.desktop" ]]; then
        log "  inode/directory handler already thunar for $CURRENT_USER - left alone."
    else
        if [[ -n "${BACKUP_DIR:-}" && -n "$current_handler" ]]; then
            mkdir -p "$BACKUP_DIR/system"
            printf '%s\n' "$current_handler" > "$BACKUP_DIR/system/xdg-mime-inode-directory.txt"
            log "  Previous inode/directory captured: $current_handler"
        fi
        if [[ "$(id -u)" -eq 0 ]]; then
            runuser -u "$CURRENT_USER" -- xdg-mime default thunar.desktop \
                inode/directory 2>/dev/null \
                || warn "  xdg-mime default failed for $CURRENT_USER (non-fatal)."
        else
            xdg-mime default thunar.desktop inode/directory 2>/dev/null \
                || warn "  xdg-mime default failed (non-fatal)."
        fi
        log "  inode/directory handler set to thunar for $CURRENT_USER."
    fi
else
    warn "  thunar not found - skipping file-manager default."
fi

# ── Theme-flip crontab (idempotent marker-block) ────────────
# Two lines verbatim from the live box: gruvbox at 16:44, nord at 06:34,
# each with a --say toast. Marker block: a re-run never duplicates it, and
# pulling the schedule is one edit between the markers. README documents it.
theme_flip_cron_block() {
    cat <<'EOF'
# >>> doris-theme-flip >>>
44 16 * * *  DISPLAY=:0 $HOME/bin/doris-theme --flip-to gruvbox --say "Hey, you see that? That's friggen magic!" >> $HOME/.local/state/doris-theme-cron.log 2>&1
34 6 * * *  DISPLAY=:0 $HOME/bin/doris-theme --flip-to nord --say "MO magic for the new day" >> $HOME/.local/state/doris-theme-cron.log 2>&1
# <<< doris-theme-flip <<<
EOF
}

# crontab as the target user whether we run as root (runuser) or plain.
user_crontab() {
    if [[ "$(id -u)" -eq 0 ]]; then
        runuser -u "$CURRENT_USER" -- crontab "$@"
    else
        crontab "$@"
    fi
}

ensure_dir "$CURRENT_HOME/.local/state"   # the cron >> log redirect lands here
if user_crontab -l 2>/dev/null | grep -qF '# >>> doris-theme-flip >>>'; then
    log "  theme-flip crontab already present - left alone."
else
    { user_crontab -l 2>/dev/null || true; theme_flip_cron_block; } | user_crontab - \
        && log "  theme-flip crontab installed (16:44 gruvbox / 06:34 nord)." \
        || warn "  theme-flip crontab install failed (non-fatal)."
fi

# ── Keep everything user-owned even when run via sudo ───────
own_as_user "$CURRENT_HOME/.config" "$CURRENT_HOME/bin" \
            "$CURRENT_HOME/.local" "$CURRENT_HOME/Pictures" \
            "$CURRENT_HOME/films.txt" "$CURRENT_HOME/handykeys.odt" "$CURRENT_HOME/.xinitrc" \
            "$CURRENT_HOME/.bashrc" "$CURRENT_HOME/.bash_aliases" \
            "$CURRENT_HOME/.bash_functions" "$CURRENT_HOME/.bashcolors" \
            "$CURRENT_HOME/.profile" "$CURRENT_HOME/.gtkrc-2.0"

# ── Zip backups ─────────────────────────────────────────────
zip_backups

log "Per-user configuration restoration complete."
exit 0
