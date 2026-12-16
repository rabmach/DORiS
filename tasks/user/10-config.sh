#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
# 10 - Per-user config restoration (dotfiles, app configs, ~/bin, films.txt,
#      Thunar scripts, wallpapers). Idempotent: existing files are backed up
#      first, so running this for a second user on the same box is safe.

set -Euo pipefail
export DORIS_DIR="${DORIS_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
source "$DORIS_DIR/lib.sh"

header "PER-USER CONFIGURATION RESTORATION"

announce "YOUR DIGS" "Now it's yours: dotfiles, ~/bin, Thunar scripts, wallpapers, films.txt - restored into your home with every existing file backed up first. Anything that needs your name or this machine's gets stamped at copy time - nothing ships in here from someone else's box."
log "Restoring for $CURRENT_USER ($CURRENT_HOME)"

# ── ~/.config/ ──────────────────────────────────────────────
if [[ -d "$DORIS_DIR/config" ]]; then
    log "Restoring ~/.config/ from doris/config/..."
    ensure_dir "$CURRENT_HOME/.config"
    for item in "$DORIS_DIR/config/"*; do
        [[ -e "$item" ]] || continue
        name=$(basename "$item")
        target="$CURRENT_HOME/.config/$name"
        if [[ -d "$item" ]]; then
            backup_and_copy_dir "$item" "$target"
        else
            backup_and_copy "$item" "$target"
        fi
    done

    # Bake in $USER / $HOSTNAME tokens across all non-executable text configs.
    log "Replacing \$USER / \$HOSTNAME tokens in config files..."
    apply_tokens_tree "$CURRENT_HOME/.config"

    # openbox autostart must be executable or nothing starts at login.
    if [[ -f "$CURRENT_HOME/.config/openbox/autostart" ]]; then
        chmod +x "$CURRENT_HOME/.config/openbox/autostart" 2>/dev/null || true
    fi
fi

# ── ~/bin/ ──────────────────────────────────────────────────
if [[ -d "$DORIS_DIR/bin" ]]; then
    log "Restoring ~/bin/ from doris/bin/..."
    ensure_dir "$CURRENT_HOME/bin"
    for item in "$DORIS_DIR/bin/"*; do
        [[ -e "$item" ]] || continue
        backup_and_copy "$item" "$CURRENT_HOME/bin/$(basename "$item")"
    done
    chmod -R +x "$CURRENT_HOME/bin/"
    log "  Made ~/bin/ executable."
fi

# ── ~/.local/share/scripts/ (Thunar custom-action scripts) ──
# BUG-017: a glob's `*` never matches names starting with `.` - that IS what
# "hidden" means, the wildcard skips them (no permission involved). So
# .common-functions.sh, .pkg-map.sh and .po/ never landed on fresh installs
# and every category script failed sourcing its helper. Mirror the home/
# block: both patterns, skip . and .. explicitly.
if [[ -d "$ASSET_SCRIPTS" ]]; then
    announce "BUILT ON GIANTS" "Your right-click menu is a mix of DORiS's own handiness and the nautilus-scripts collection from https://github.com/cfgnunes/nautilus-scripts - carried inside the kit so a restore needs no network. DORiS is built on the shoulders of giants and we never hide from that: we sing the praises of the ecosystem. It is a snapshot in time; upstream improves it now and then."
    log "Restoring ~/.local/share/scripts/ ..."
    ensure_dir "$CURRENT_HOME/.local/share"
    for item in "$ASSET_SCRIPTS/".* "$ASSET_SCRIPTS/"*; do
        name=$(basename "$item")
        case "$name" in .|..) continue ;; esac
        [[ -e "$item" ]] || continue
        if [[ -d "$item" ]]; then
            backup_and_copy_dir "$item" "$CURRENT_HOME/.local/share/scripts/$name"
        else
            backup_and_copy "$item" "$CURRENT_HOME/.local/share/scripts/$name"
        fi
    done
    chmod -R +x "$CURRENT_HOME/.local/share/scripts/"
    log "  Made ~/.local/share/scripts/ executable."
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
    ensure_dir "$CURRENT_HOME"
    for item in "$DORIS_DIR/home/".* "$DORIS_DIR/home/"*; do
        name=$(basename "$item")
        case "$name" in .|..) continue ;; esac
        [[ -e "$item" ]] || continue
        if [[ -d "$item" ]]; then
            backup_and_copy_dir "$item" "$CURRENT_HOME/$name"
        else
            backup_and_copy "$item" "$CURRENT_HOME/$name"
        fi
    done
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
    ensure_dir "$CURRENT_HOME/Pictures"
    for item in "$DORIS_DIR/Pictures/"*; do
        [[ -e "$item" ]] || continue
        name=$(basename "$item")
        if [[ -d "$item" ]]; then
            backup_and_copy_dir "$item" "$CURRENT_HOME/Pictures/$name"
        else
            backup_and_copy "$item" "$CURRENT_HOME/Pictures/$name"
        fi
    done
fi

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
    if [[ -n "${BACKUP_DIR:-}" ]]; then
        if [[ "$(id -u)" -eq 0 ]]; then
            mkdir -p "$BACKUP_DIR/system"
            runuser -u "$CURRENT_USER" -- xdg-mime query default inode/directory 2>/dev/null \
                > "$BACKUP_DIR/system/xdg-mime-inode-directory.txt" || true
            log "  Previous inode/directory captured: $(cat "$BACKUP_DIR/system/xdg-mime-inode-directory.txt" 2>/dev/null || echo NONE)"
        else
            mkdir -p "$BACKUP_DIR/system"
            xdg-mime query default inode/directory 2>/dev/null \
                > "$BACKUP_DIR/system/xdg-mime-inode-directory.txt" || true
            log "  Previous inode/directory captured: $(cat "$BACKUP_DIR/system/xdg-mime-inode-directory.txt" 2>/dev/null || echo NONE)"
        fi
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
            "$CURRENT_HOME/films.txt" "$CURRENT_HOME/.xinitrc" \
            "$CURRENT_HOME/.bashrc" "$CURRENT_HOME/.bash_aliases" \
            "$CURRENT_HOME/.bash_functions" "$CURRENT_HOME/.bashcolors" \
            "$CURRENT_HOME/.profile" "$CURRENT_HOME/.gtkrc-2.0"

# ── Zip backups ─────────────────────────────────────────────
zip_backups

log "Per-user configuration restoration complete."
exit 0
