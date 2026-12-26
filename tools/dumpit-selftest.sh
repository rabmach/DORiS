#!/usr/bin/env bash
# 2026 machiner opencode
# dumpit-selftest — exercises dumpit restore, backup, cron and doctor modes
# in throwaway HOME sandboxes; never touches real media or the real crontab.
# Run: ~/bin/dumpit-selftest.sh  (or from DORiS: tools/dumpit-selftest.sh)
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DUMPIT="${DUMPIT:-$HERE/../bin/dumpit}"
[ -x "$DUMPIT" ] || { echo "no dumpit at $DUMPIT" >&2; exit 1; }
REAL_RSYNC="$(command -v rsync)"
REAL_DF="$(command -v df)"
REAL_SHA256="$(command -v sha256sum)"

PASS=0 FAIL=0 FAILED=()
ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); FAILED+=("$1"); printf '  FAIL %s%s\n' "$1" "${2:+ — $2}"; }
check(){ local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }

stub_write() {
    local path="$1"
    cat > "$path"
    chmod +x "$path"
}

# Build a fresh sandbox HOME. "restore" (default) adds a snapshot fixture;
# "backup" starts blank for backup/cron/doctor tests.
new_sandbox() {
    local fixture="${1:-restore}"
    SB="$(mktemp -d "${TMPDIR:-/tmp}/dumpit-selftest.XXXXXX")"
    H="$SB/home"; SNAP="$SB/snap/2026-12-25"; BASE="$SB/snap"
    FAKEBIN="$SB/bin"
    mkdir -p "$H/.config" "$H/.local/state" "$FAKEBIN"

    if [ "$fixture" = restore ]; then
        mkdir -p "$SNAP/Documents/sub" "$SNAP/Pictures"
        printf 'hello new\n'   > "$SNAP/new.txt"
        printf 'updated\n'     > "$SNAP/changed.txt"
        printf 'inside\n'      > "$SNAP/Documents/sub/deep.txt"
        printf 'logo\n'        > "$SNAP/Pictures/pic.png"
        ln -s new.txt "$SNAP/link-to-new"
        # destination starts with an older version of changed.txt
        mkdir -p "$H/Documents"
        printf 'old content\n' > "$H/changed.txt"
    fi

    stub_write "$FAKEBIN/notify-send" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${NOTIFY_LOG:-/dev/null}"
exit 0
EOF
    # Stub zenity: logs every call, answers from Z_* env vars / files.
    stub_write "$FAKEBIN/zenity" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${Z_LOG:-/dev/null}"
all=" $* "
case "$all" in
  *" --file-selection "*)
      if [[ "$all" == *" --multiple "* ]]; then printf '%s' "${Z_PICKS:-}"
      elif [[ "$all" == *"where to put files"* ]]; then printf '%s' "${Z_DEST_DIR:-}"
      elif [[ "$all" == *" --directory "* ]]; then printf '%s' "${Z_BASE_DIR:-}"
      else printf '%s' "${Z_FILE:-}"; fi ;;
  *" --text-info "*)
      exit "${Z_CONFIRM_RC:-0}" ;;
  *" --list "*)
      printf '%s' "${Z_SNAP:-}" ;;
  *" --question "*)
      exit "${Z_QUESTION_RC:-0}" ;;
  *" --progress "*)
      cat >/dev/null || true
      exit 0 ;;
esac
exit 0
EOF
    SHARED_TMP="$SB/tmp"; mkdir -p "$SHARED_TMP"
}

set_base() {
    printf '%s\n' "$1" > "$H/.config/dumpit"
}

run_doctor() {
    env HOME="$H" PATH="$BFAKEBIN:$PATH" DUMPIT_NOGUI=1 "$DUMPIT" --doctor 2>&1
}

run_verify() {
    env HOME="$H" PATH="$BFAKEBIN:$PATH" DUMPIT_NOGUI=1 "$DUMPIT" --verify "$@" 2>&1
}

snapshot_dirs() {
    find "$BASE" -mindepth 1 -maxdepth 1 -type d -name '20*' 2>/dev/null | sort
}

fresh_zenity_log() {
    Z_LOG="$SB/zenity.log"; : > "$Z_LOG"; export Z_LOG
}

run_restore() {
    # runs dumpit --restore with sandbox HOME and no GUI unless caller sets GUI=1
    local gui="${GUI:-0}"
    if [ "$gui" = 1 ]; then
        env -u DUMPIT_NOGUI HOME="$H" PATH="$FAKEBIN:$PATH" DISPLAY=:99 TMPDIR="$SHARED_TMP" "$DUMPIT" --restore "$@"
    else
        env HOME="$H" PATH="$FAKEBIN:$PATH" DUMPIT_NOGUI=1 TMPDIR="$SHARED_TMP" "$DUMPIT" --restore "$@" < /dev/null
    fi
}

cleanup() { [ -n "${SB:-}" ] && rm -rf "$SB"; }

# ---------------------------------------------------------------- 1. preview
echo "restore: preview is read-only and reports counts"
new_sandbox
out="$(run_restore --from "$SNAP" --pick new.txt --pick changed.txt --to "$H" 2>&1)"; rc=$?
check "preview exits 0" [ "$rc" -eq 0 ]
check "preview mentions New files: 1" grep -q 'New files: 1' <<<"$out"
check "preview mentions Changed: 1" grep -q 'Changed: 1' <<<"$out"
check "preview left new.txt absent" [ ! -e "$H/new.txt" ]
check "preview left changed.txt untouched" grep -qx 'old content' "$H/changed.txt"
check "preview says preview only" grep -qi 'preview only' <<<"$out"
out="$(run_restore --from "$SNAP" --pick new.txt --to "$SB/missing-dest/deep" 2>&1)"; rc=$?
check "preview to missing dest exits 0" [ "$rc" -eq 0 ]
check "preview did not create destination" [ ! -e "$SB/missing-dest" ]
cleanup

# ---------------------------------------------------------------- 2. apply
echo "restore: apply writes files, creates dirs, restores symlinks, backs up overwrites"
new_sandbox
out="$(run_restore --apply --from "$SNAP" --pick new.txt --pick changed.txt \
        --pick Documents/sub --pick link-to-new --to "$H" 2>&1)"; rc=$?
check "apply exits 0" [ "$rc" -eq 0 ]
check "new file restored" grep -qx 'hello new' "$H/new.txt"
check "changed file restored" grep -qx 'updated' "$H/changed.txt"
check "nested dir restored" grep -qx 'inside' "$H/Documents/sub/deep.txt"
check "symlink restored as symlink" [ -L "$H/link-to-new" ]
check "symlink target correct" [ "$(readlink "$H/link-to-new")" = new.txt ]
bk="$(find "$H/.local/state/dumpit/restore-backups" -type f -name changed.txt 2>/dev/null | head -1)"
check "old file backed up" [ -n "$bk" ]
check "backup holds old content" grep -qx 'old content' "${bk:-/nonexistent}"
check "non-tty restore still reports backup path" grep -q 'Replaced files saved under' <<<"$out"
out2="$(run_restore --from "$SNAP" --pick new.txt --pick changed.txt \
        --pick Documents/sub --pick link-to-new --to "$H" 2>&1)"
check "second preview says nothing to restore" grep -qi 'nothing to restore' <<<"$out2"
cleanup

# ---------------------------------------------------------------- 3. dir preview
echo "restore: preview counts files inside a picked directory"
new_sandbox
out="$(run_restore --from "$SNAP" --pick Documents --to "$H" 2>&1)"; rc=$?
check "dir preview exits 0" [ "$rc" -eq 0 ]
check "dir preview counts new file" grep -q 'New files: 1' <<<"$out"
check "dir preview counts new dir" grep -q 'New dirs: 1' <<<"$out"
out="$(run_restore --apply --from "$SNAP" --pick Documents --to "$H" 2>&1)"
check "dir apply puts deep file" grep -qx 'inside' "$H/Documents/sub/deep.txt"
out="$(run_restore --from "$SNAP" --pick Documents --to "$H" 2>&1)"
check "dir preview after apply says nothing to restore" grep -qi 'nothing to restore' <<<"$out"
cleanup

# ---------------------------------------------------------------- 4. symlink preview
echo "restore: preview sees symlink picks (and dangling symlink picks)"
new_sandbox
ln -s /does/not/exist "$SNAP/dangling"
out="$(run_restore --from "$SNAP" --pick link-to-new --pick dangling --to "$H" 2>&1)"; rc=$?
check "symlink preview exits 0" [ "$rc" -eq 0 ]
check "symlink preview counts symlinks" grep -q 'Symlinks: 2' <<<"$out"
out="$(run_restore --apply --from "$SNAP" --pick dangling --to "$H" 2>&1)"; rc=$?
check "dangling symlink apply exits 0" [ "$rc" -eq 0 ]
check "dangling symlink exists" [ -L "$H/dangling" ]
check "dangling symlink target" [ "$(readlink "$H/dangling")" = /does/not/exist ]
cleanup

# ---------------------------------------------------------------- 5. list / from latest
echo "restore: --list and --from latest pick newest snapshot"
new_sandbox
mkdir -p "$BASE/2026-11-01" "$BASE/2026-12-20"
printf old > "$BASE/2026-11-01/which.txt"
printf newer > "$BASE/2026-12-20/which.txt"
printf newest > "$SNAP/which.txt"
set_base "$BASE"
out="$(run_restore --list 2>&1)"; rc=$?
check "--list exits 0" [ "$rc" -eq 0 ]
check "--list newest first" [ "$(head -1 <<<"$out")" = 2026-12-25 ]
out="$(run_restore --from latest --pick which.txt --to "$H" 2>&1)"
check "--from latest previews which.txt" grep -q 'which.txt' <<<"$out"
out="$(run_restore --apply --from latest --pick which.txt --to "$H" 2>&1)"
check "--from latest restored newest content" grep -qx 'newest' "$H/which.txt"
cleanup

# ---------------------------------------------------------------- 6. rejection
echo "restore: refuses traversal and out-of-snapshot picks"
new_sandbox
printf 'secret\n' > "$SB/secret.txt"
out="$(run_restore --from "$SNAP" --pick ../secret.txt --to "$H" 2>&1)"; rc=$?
check "traversal pick rejected (exit 1)" [ "$rc" -eq 1 ]
check "traversal did not copy secret" [ ! -e "$H/secret.txt" ]
out="$(run_restore --from "$SNAP" --pick "$SB/secret.txt" --to "$H" 2>&1)"; rc=$?
check "absolute pick outside snapshot rejected" [ "$rc" -eq 1 ]
check "absolute pick did not copy secret" [ ! -e "$H/secret.txt" ]
out="$(run_restore --from "$SNAP" --pick nope.txt --to "$H" 2>&1)"; rc=$?
check "nonexistent pick rejected" [ "$rc" -eq 1 ]
cleanup

# ---------------------------------------------------------------- 7. zenity interactive
echo "restore: zenity dialogs (base ask, snapshot list, file picker, destination, confirm, progress, done)"
new_sandbox
rm -f "$H/.config/dumpit"
fresh_zenity_log
export Z_BASE_DIR="$BASE" Z_SNAP="2026-12-25" Z_PICKS="$SNAP/new.txt"$'\n'"$SNAP/Pictures/pic.png" Z_CONFIRM_RC=0 Z_DEST_DIR="$H"
out="$(GUI=1 run_restore 2>&1)"; rc=$?
check "GUI run exits 0" [ "$rc" -eq 0 ]
check "GUI asked for dump base" grep -q 'where are your dumps' "$Z_LOG"
check "GUI asked snapshot list" grep -q 'choose snapshot' "$Z_LOG"
check "GUI file picker got snapshot filename" grep -q -- "--file-selection --multiple" "$Z_LOG"
check "GUI asked restore destination" grep -q 'where to put files' "$Z_LOG"
check "GUI showed confirm preview" grep -q -- '--text-info' "$Z_LOG"
check "GUI showed restore progress" grep -q -- '--progress' "$Z_LOG"
check "GUI showed restore complete" grep -q -- '--info' "$Z_LOG"
check "GUI restored picked file" grep -qx 'hello new' "$H/new.txt"
check "GUI restored picked dir/file" grep -qx 'logo' "$H/Pictures/pic.png"
check "GUI did not write to ~/.config/dumpit" [ ! -e "$H/.config/dumpit" ]
# alternate destination from chooser
new_sandbox
mkdir -p "$SB/altdest"
fresh_zenity_log
export Z_BASE_DIR="$BASE" Z_SNAP="2026-12-25" Z_PICKS="$SNAP/new.txt" Z_CONFIRM_RC=0 Z_DEST_DIR="$SB/altdest"
out="$(GUI=1 run_restore 2>&1)"; rc=$?
check "GUI alternate destination exits 0" [ "$rc" -eq 0 ]
check "GUI alternate destination got file" grep -qx 'hello new' "$SB/altdest/new.txt"
check "GUI alternate destination left home alone" [ ! -e "$H/new.txt" ]
# cancel path
new_sandbox
fresh_zenity_log
export Z_BASE_DIR="$BASE" Z_SNAP="2026-12-25" Z_PICKS="$SNAP/new.txt" Z_CONFIRM_RC=1 Z_DEST_DIR="$H"
out="$(GUI=1 run_restore 2>&1)"; rc=$?
check "GUI cancel exits 1" [ "$rc" -eq 1 ]
check "GUI cancel did not restore" [ ! -e "$H/new.txt" ]
# apply failure shows error dialog
new_sandbox
mkdir -p "$SB/ro"; chmod 555 "$SB/ro"
fresh_zenity_log
export Z_BASE_DIR="$BASE" Z_SNAP="2026-12-25" Z_PICKS="" Z_CONFIRM_RC=0 Z_DEST_DIR="$H"
out="$(GUI=1 run_restore --apply --from "$SNAP" --pick new.txt --to "$SB/ro" 2>&1)"; rc=$?
check "GUI failed restore exits 1" [ "$rc" -eq 1 ]
check "GUI failed restore shows error dialog" grep -q -- '--error' "$Z_LOG"
chmod 755 "$SB/ro"
cleanup

# ================================================================ Phase A
# Backup-side sandbox: fake drive detection, crontab, notify; real rsync
# unless FAIL_RSYNC=1 (then a stub leaves a partial snapshot and fails).
new_backup_sandbox() {
    new_sandbox backup
    BFAKEBIN="$SB/bfake"; mkdir -p "$BFAKEBIN"
    cp "$FAKEBIN/notify-send" "$FAKEBIN/zenity" "$BFAKEBIN/"
    stub_write "$BFAKEBIN/lsblk" <<'EOF'
#!/usr/bin/env bash
printf '/media/fake\n'
EOF
    stub_write "$BFAKEBIN/findmnt" <<'EOF'
#!/usr/bin/env bash
if [ -n "${FAKE_FINDMNT_OUT+x}" ]; then
    printf '%s\n' "$FAKE_FINDMNT_OUT"
else
    printf '/media/fake\n'
fi
EOF
    stub_write "$BFAKEBIN/df" <<EOF
#!/usr/bin/env bash
if [ -n "\${FAKE_DF_FREE_KB:-}" ]; then
    printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
    printf 'fake 1000000 100 %s 1%% %s\n' "\$FAKE_DF_FREE_KB" "\${!#}"
else
    exec "$REAL_DF" "\$@"
fi
EOF
    stub_write "$BFAKEBIN/crontab" <<'EOF'
#!/usr/bin/env bash
cr="${FAKE_CRONTAB:?}"
case "${1:-}" in
  -l)
      if [ -n "${FAKE_CRONTAB_FAIL:-}" ]; then
          echo "crontab: permission denied" >&2
          exit 1
      fi
      if [ -f "$cr" ]; then cat "$cr"; else echo "no crontab for ${USER:-user}" >&2; exit 1; fi
      ;;
  -)  cat > "$cr" ;;
esac
EOF
    stub_write "$BFAKEBIN/sudo" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${SUDO_LOG:-/dev/null}"
exit 0
EOF
    stub_write "$BFAKEBIN/sha256sum" <<EOF
#!/usr/bin/env bash
if [ "\${FAIL_MANIFEST:-0}" = 1 ]; then
    echo "sha256sum: simulated failure" >&2
    exit 1
fi
exec "$REAL_SHA256" "\$@"
EOF
    stub_write "$BFAKEBIN/rsync" <<EOF
#!/usr/bin/env bash
is_dry=0
for a in "\$@"; do
    [ "\$a" = "--dry-run" ] && is_dry=1
done
if [ "\$is_dry" = 1 ] && [ -n "\${FAKE_ESTIMATE_BYTES:-}" ]; then
    printf 'Total transferred file size: %s bytes\n' "\$FAKE_ESTIMATE_BYTES"
    exit 0
fi
if [ "\$is_dry" = 0 ] && [ "\${FAIL_RSYNC:-0}" = 1 ]; then
    dest="\${!#}"
    mkdir -p "\$dest"
    printf 'partial\n' > "\$dest/partial.txt"
    echo "rsync: simulated failure" >&2
    exit 23
fi
if [ "\$is_dry" = 0 ] && [ "\${SLOW_RSYNC:-0}" = 1 ]; then
    touch "\${SLOW_MARKER:?}"
    sleep 2
fi
exec "$REAL_RSYNC" "\$@"
EOF
    BASE="$SB/backupbase"
    mkdir -p "$BASE"
    set_base "$BASE"
    printf 'precious\n' > "$H/important.txt"
    FAKE_CRONTAB="$SB/crontab"
    export FAKE_CRONTAB
}

run_backup() {
    env HOME="$H" PATH="$BFAKEBIN:$PATH" TMPDIR="$SHARED_TMP" \
        DUMPIT_NOGUI=1 "$DUMPIT" "$@" < /dev/null
}

run_backup_gui() {
    env -u DUMPIT_NOGUI HOME="$H" PATH="$BFAKEBIN:$PATH" DISPLAY=:99 \
        TMPDIR="$SHARED_TMP" "$DUMPIT" "$@" < /dev/null
}

echo "backup: failed rsync quarantines partial snapshot and skips latest"
new_backup_sandbox
out="$(FAIL_RSYNC=1 run_backup --cron 2>&1)"; rc=$?
check "failed backup exits nonzero" [ "$rc" -ne 0 ]
check "failed backup logs error" grep -qi 'fail\|error' <<<"$out"
check "failed backup leaves no dated snapshot" [ -z "$(snapshot_dirs)" ]
check "failed backup quarantined under .incomplete" [ "$(find "$BASE/.incomplete" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)" -eq 1 ]
check "failed backup did not point latest" [ ! -e "$BASE/latest" ]
out="$(run_backup --cron 2>&1)"; rc=$?
check "next backup succeeds" [ "$rc" -eq 0 ]
check "next backup makes a dated snapshot" [ -n "$(snapshot_dirs)" ]
check "next backup sets latest" [ -L "$BASE/latest" ]
snapdir="$(snapshot_dirs | head -1)"
check "successful snapshot has the home file" grep -qx 'precious' "$snapdir/important.txt"
check "bootstrap dumpit saved in dump base" [ -x "$BASE/.dumpit/dumpit" ]
check "bootstrap matches running dumpit" cmp -s "$BASE/.dumpit/dumpit" "$DUMPIT"
out="$(run_restore --list 2>&1)"
check "--list hides .incomplete" bash -c '! grep -q "\.incomplete" <<<"$1"' _ "$out"
cleanup

echo "backup: concurrent run is refused by lock"
new_backup_sandbox
first_out="$SB/first.out"
( SLOW_RSYNC=1 SLOW_MARKER="$SB/rsync-started" run_backup --cron >"$first_out" 2>&1 ) &
first_pid=$!
for _i in $(seq 1 100); do [ -e "$SB/rsync-started" ] && break; sleep 0.05; done
out="$(run_backup --cron 2>&1)"; rc=$?
wait "$first_pid"; first_rc=$?
check "first backup succeeds" [ "$first_rc" -eq 0 ]
check "locked run exits 0 (skip)" [ "$rc" -eq 0 ]
check "locked run says already running" grep -qi 'already running\|skipping' <<<"$out"
check "exactly one snapshot exists" [ "$(snapshot_dirs | wc -l)" -eq 1 ]
cleanup

echo "backup: first successful run installs daily cron once, cron mode skips cleanly"
new_backup_sandbox
out="$(run_backup --cron 2>&1)"; rc=$?
check "cron-mode backup succeeds" [ "$rc" -eq 0 ]
check "cron marker installed" grep -q '# >>> dumpit daily >>>' "$FAKE_CRONTAB"
check "cron line calls --cron" grep -q -- '--cron' "$FAKE_CRONTAB"
check "cron line redirects to dumpit-cron.log" grep -q 'dumpit-cron.log' "$FAKE_CRONTAB"
out="$(run_backup --cron 2>&1)"; rc=$?
check "second run succeeds" [ "$rc" -eq 0 ]
check "cron marker not duplicated" [ "$(grep -c '# >>> dumpit daily >>>' "$FAKE_CRONTAB")" -eq 1 ]
# unmounted / missing base: cron skips with rc 0 and alerts loudly
set_base "$SB/not-mounted"
NOTIFY_LOG="$SB/notify.log"; : > "$NOTIFY_LOG"; export NOTIFY_LOG
out="$(run_backup --cron 2>&1)"; rc=$?
check "cron mode missing base exits 0" [ "$rc" -eq 0 ]
check "cron mode says skipping" grep -qi 'skip' <<<"$out"
check "cron mode missing base sends critical notification" grep -q -- '-u critical' "$NOTIFY_LOG"
check "cron missing-base notification names drive/base" grep -q 'not-mounted' "$NOTIFY_LOG"
new_backup_sandbox
set_base "$SB/not-mounted"
fresh_zenity_log; export Z_SNAP=""
NOTIFY_LOG="$SB/notify.log"; : > "$NOTIFY_LOG"; export NOTIFY_LOG
out="$(run_backup_gui --cron 2>&1)"; rc=$?
check "GUI cron missing base exits 0" [ "$rc" -eq 0 ]
check "GUI cron missing base shows error dialog" grep -q -- '--error' "$Z_LOG"
check "GUI cron missing base notifies critical" grep -q -- '-u critical' "$NOTIFY_LOG"
unset NOTIFY_LOG Z_LOG Z_SNAP
cleanup

echo "backup: zenity dialogs (confirm, progress, complete) and tty confirm"
new_backup_sandbox
fresh_zenity_log; export Z_SNAP="" Z_QUESTION_RC=0
out="$(run_backup_gui 2>&1)"; rc=$?
check "GUI backup exits 0" [ "$rc" -eq 0 ]
check "GUI backup asked confirm" grep -q 'confirm backup' "$Z_LOG"
check "GUI backup showed excludes checklist" grep -q 'Exclude from backup' "$Z_LOG"
check "GUI backup showed progress" grep -q -- '--progress' "$Z_LOG"
check "GUI backup showed completion dialog" grep -q -- '--info' "$Z_LOG"
check "GUI backup wrote a snapshot" [ -n "$(snapshot_dirs)" ]
unset Z_SNAP Z_QUESTION_RC
new_backup_sandbox
out="$(printf 'Y\nn\nn\nn\nn\nn\nn\nn\n' | env HOME="$H" PATH="$BFAKEBIN:$PATH" TMPDIR="$SHARED_TMP" DUMPIT_NOGUI=1 "$DUMPIT" 2>&1)"; rc=$?
check "tty declined backup exits 1" [ "$rc" -eq 1 ]
check "tty declined backup says cancelled" grep -qi 'cancelled' <<<"$out"
check "tty declined backup made no snapshot" [ -z "$(snapshot_dirs)" ]
new_backup_sandbox
out="$(printf 'Y\nn\nn\nn\nn\nn\nn\n\n' | env HOME="$H" PATH="$BFAKEBIN:$PATH" TMPDIR="$SHARED_TMP" DUMPIT_NOGUI=1 "$DUMPIT" 2>&1)"; rc=$?
check "tty accepted backup exits 0" [ "$rc" -eq 0 ]
check "tty backup prints completion summary" grep -q 'Snapshot:' <<<"$out"
check "tty backup prints stats summary" grep -q 'Number of files:' <<<"$out"
new_backup_sandbox
fresh_zenity_log; export Z_SNAP=""
out="$(FAIL_RSYNC=1 run_backup_gui 2>&1)"; rc=$?
check "GUI failed backup exits nonzero" [ "$rc" -ne 0 ]
check "GUI failed backup shows error dialog" grep -q -- '--error' "$Z_LOG"
unset Z_SNAP
cleanup

echo "backup: retention keeps newest 3, prunes old snapshots/partials, marks immutable"
new_backup_sandbox
for d in 2026-01-01 2026-02-01 2026-03-01 2026-04-01; do
    mkdir -p "$BASE/$d"
    printf '%s\n' "$d" > "$BASE/$d/tag"
done
mkdir -p "$BASE/.incomplete/old-partial" "$BASE/.dumpit/manifests" "$BASE/zz-notes"
printf 'partial\n' > "$BASE/.incomplete/old-partial/f"
printf 'old\n' > "$BASE/.dumpit/manifests/2026-01-01.sha256"
printf 'old partial\n' > "$BASE/.dumpit/manifests/old-partial.sha256"
printf 'note\n' > "$BASE/zz-notes/tag"
SUDO_LOG="$SB/sudo.log"; : > "$SUDO_LOG"; export SUDO_LOG
out="$(run_backup --cron 2>&1)"; rc=$?
check "retention backup succeeds" [ "$rc" -eq 0 ]
check "newest 3 snapshots kept" bash -c '[ -d "$1/2026-12-25" ] && [ -d "$1/2026-04-01" ] && [ -d "$1/2026-03-01" ]' _ "$BASE"
check "older snapshots pruned" bash -c '[ ! -e "$1/2026-02-01" ] && [ ! -e "$1/2026-01-01" ]' _ "$BASE"
check "old partial quarantine pruned" [ ! -e "$BASE/.incomplete/old-partial" ]
check "old manifest pruned" [ ! -e "$BASE/.dumpit/manifests/2026-01-01.sha256" ]
check "old partial manifest pruned" [ ! -e "$BASE/.dumpit/manifests/old-partial.sha256" ]
check "arbitrary base dir untouched" grep -qx 'note' "$BASE/zz-notes/tag"
check "arbitrary base dir not made immutable" bash -c '! grep -q zz-notes "$1"' _ "$SUDO_LOG"
check "new snapshot marked immutable" grep -q 'chattr +i' "$SUDO_LOG"
check "pruned snapshot unlocked before removal" grep -q 'chattr -i' "$SUDO_LOG"
unset SUDO_LOG
cleanup

echo "backup: preflight halts on low free floor and on insufficient estimated space"
new_backup_sandbox
out="$(FAKE_DF_FREE_KB=512 run_backup --cron 2>&1)"; rc=$?
check "preflight low floor exits nonzero" [ "$rc" -ne 0 ]
check "preflight low floor explains space" grep -qi 'free space' <<<"$out"
check "preflight low floor wrote no snapshot" [ -z "$(snapshot_dirs)" ]
check "preflight low floor left no partial" [ ! -d "$BASE/.incomplete" ]
out="$(FAKE_DF_FREE_KB=2097152 FAKE_ESTIMATE_BYTES=3000000000 run_backup --cron 2>&1)"; rc=$?
check "preflight estimate failure exits nonzero" [ "$rc" -ne 0 ]
check "preflight estimate failure explains space" grep -qi 'free space\|need' <<<"$out"
check "preflight estimate failure wrote no snapshot" [ -z "$(snapshot_dirs)" ]
cleanup

echo "backup: caches excluded at any depth, isos included, hardlinks preserved"
new_backup_sandbox
for cdir in .cache proj/cache proj/Cache caches .caches-old cache2 proj/Cache_Data proj/cache-data; do
    mkdir -p "$H/$cdir"
    printf 'junk\n' > "$H/$cdir/junk"
done
printf 'iso\n' > "$H/example.iso"
printf 'same inode\n' > "$H/hl1"
ln "$H/hl1" "$H/hl2"
out="$(run_backup --cron 2>&1)"; rc=$?
check "cache/iso backup succeeds" [ "$rc" -eq 0 ]
snap="$(snapshot_dirs | head -1)"
for cdir in .cache proj/cache proj/Cache caches .caches-old cache2 proj/Cache_Data proj/cache-data; do
    check "$cdir cache excluded" [ ! -e "$snap/$cdir/junk" ]
done
check "iso included" grep -qx 'iso' "$snap/example.iso"
check "hardlinks preserved in snapshot" [ "$(stat -c %i "$snap/hl1")" = "$(stat -c %i "$snap/hl2")" ]
cleanup

echo "backup: stale saved iso exclusion is ignored, other saved excludes remain"
new_backup_sandbox
printf '%s\n' '--exclude=*.iso' '--exclude=Music' > "$H/.config/dumpit.excludes"
mkdir -p "$H/Music" "$H/isos"
printf 'song\n' > "$H/Music/song.txt"
printf 'iso\n' > "$H/isos/test.iso"
out="$(run_backup --cron 2>&1)"; rc=$?
check "stale-iso test backup succeeds" [ "$rc" -eq 0 ]
snap="$(snapshot_dirs | head -1)"
check "saved Music exclusion still applied" [ ! -e "$snap/Music/song.txt" ]
check "stale iso exclusion not applied" grep -qx 'iso' "$snap/isos/test.iso"
cleanup

echo "backup: manifest failure rejects and quarantines the snapshot"
new_backup_sandbox
out="$(FAIL_MANIFEST=1 run_backup --cron 2>&1)"; rc=$?
check "manifest failure exits nonzero" [ "$rc" -ne 0 ]
check "manifest failure leaves no dated snapshot" [ -z "$(snapshot_dirs)" ]
check "manifest failure leaves latest absent" [ ! -e "$BASE/latest" ]
check "manifest failure quarantines snapshot" [ "$(find "$BASE/.incomplete" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)" -eq 1 ]
check "manifest failure wrote no manifest" [ -z "$(find "$BASE/.dumpit/manifests" -type f -name '*.sha256' 2>/dev/null)" ]
check "manifest failure leaves no temp files" [ -z "$(find "$BASE/.dumpit/manifests" -type f 2>/dev/null)" ]
cleanup

echo "backup: manifests + --verify catch corruption; checksum catches same-size/mtime edits"
new_backup_sandbox
out="$(run_backup --cron 2>&1)"; rc=$?
snap="$(snapshot_dirs | head -1)"
sname="$(basename "$snap")"
check "manifest written" [ -s "$BASE/.dumpit/manifests/$sname.sha256" ]
check "backup log announces manifest step" grep -q 'Writing sha256 manifest' <<<"$out"
check "manifest leaves no temp file" [ -z "$(find "$BASE/.dumpit/manifests" -name '.*.tmp' 2>/dev/null)" ]
out="$(run_verify "$sname" 2>&1)"; rc=$?
check "verify clean snapshot exits 0" [ "$rc" -eq 0 ]
printf 'corrupt\n' > "$snap/important.txt"
out="$(run_verify "$sname" 2>&1)"; rc=$?
check "verify corrupted snapshot exits 1" [ "$rc" -eq 1 ]
check "verify reports mismatch" grep -qi 'fail\|mismatch\|changed' <<<"$out"
cleanup
new_backup_sandbox
run_backup --cron >/dev/null 2>&1
touch -r "$H/important.txt" "$SB/mtime-ref"
printf 'PRECIOUS\n' > "$H/important.txt"
touch -r "$SB/mtime-ref" "$H/important.txt"
out="$(run_backup --cron 2>&1)"; rc=$?
snap2="$(snapshot_dirs | tail -1)"
check "second backup same day succeeds" [ "$rc" -eq 0 ]
check "checksum backup captured same-size same-mtime edit" grep -qx 'PRECIOUS' "$snap2/important.txt"
out="$(run_verify 2>&1)"; rc=$?
check "verify latest snapshot exits 0" [ "$rc" -eq 0 ]
cleanup

echo "backup: transient crontab read failure neither wipes nor installs cron"
new_backup_sandbox
printf '# keep-me\n' > "$FAKE_CRONTAB"
export FAKE_CRONTAB_FAIL=1
out="$(run_backup --cron 2>&1)"; rc=$?
unset FAKE_CRONTAB_FAIL
check "backup still succeeds when crontab read fails" [ "$rc" -eq 0 ]
check "existing crontab preserved" grep -qx '# keep-me' "$FAKE_CRONTAB"
check "no cron marker written on read failure" bash -c '! grep -q "dumpit daily" "$1"' _ "$FAKE_CRONTAB"
cleanup

echo "cli: --help prints usage without dialogs; unknown options are rejected"
new_sandbox
fresh_zenity_log
out="$(env HOME="$H" PATH="$FAKEBIN:$PATH" DISPLAY=:99 TMPDIR="$SHARED_TMP" "$DUMPIT" --help 2>&1)"; rc=$?
check "--help exits 0" [ "$rc" -eq 0 ]
check "--help lists restore" grep -q -- '--restore' <<<"$out"
check "--help lists cron" grep -q -- '--cron' <<<"$out"
check "--help lists doctor" grep -q -- '--doctor' <<<"$out"
check "--help opened no dialog" [ ! -s "$Z_LOG" ]
out="$(env HOME="$H" PATH="$FAKEBIN:$PATH" DISPLAY=:99 TMPDIR="$SHARED_TMP" "$DUMPIT" -help 2>&1)"; rc=$?
check "unknown -help rejected (exit 2)" [ "$rc" -eq 2 ]
check "unknown option names itself" grep -q 'unknown option: -help' <<<"$out"
check "unknown option opened no dialog" [ ! -s "$Z_LOG" ]
out="$(env HOME="$H" PATH="$FAKEBIN:$PATH" DISPLAY=:99 TMPDIR="$SHARED_TMP" "$DUMPIT" --doctor --cron 2>&1)"; rc=$?
check "conflicting mode options rejected (exit 2)" [ "$rc" -eq 2 ]
check "conflicting modes explained" grep -qi 'conflicting' <<<"$out"
out="$(env HOME="$H" PATH="$FAKEBIN:$PATH" DISPLAY=:99 TMPDIR="$SHARED_TMP" "$DUMPIT" --new --cron 2>&1)"; rc=$?
check "--new with --cron rejected (exit 2)" [ "$rc" -eq 2 ]
check "--new conflict explained" grep -qi 'cannot be combined' <<<"$out"
check "conflicts opened no dialog" [ ! -s "$Z_LOG" ]
cleanup

echo "doctor: reports base, snapshots, partials, and fails on missing base"
new_backup_sandbox
mkdir -p "$BASE/2026-12-25" "$BASE/.incomplete/2026-12-24-x"
out="$(run_doctor)"; rc=$?
check "doctor with snapshot exits 0" [ "$rc" -eq 0 ]
check "doctor names the snapshot" grep -q '2026-12-25' <<<"$out"
check "doctor notes incomplete partial" grep -qi 'incomplete\|partial' <<<"$out"
set_base "$SB/not-mounted"
out="$(run_doctor)"; rc=$?
check "doctor missing base exits 1" [ "$rc" -eq 1 ]
check "doctor missing base explains" grep -qi 'not mounted\|missing' <<<"$out"
set_base "$BASE"
mkdir -p "$SB/emptybase"; set_base "$SB/emptybase"
out="$(run_doctor)"; rc=$?
check "doctor empty base exits 1" [ "$rc" -eq 1 ]
check "doctor empty base says no snapshots" grep -qi 'no snapshot' <<<"$out"
set_base "$BASE"
out="$(FAKE_FINDMNT_OUT= run_doctor)"; rc=$?
check "doctor existing dir but not mounted exits 1" [ "$rc" -eq 1 ]
check "doctor not mounted explains" grep -qi 'not mounted\|missing' <<<"$out"
out="$(FAKE_DF_FREE_KB=1024 run_doctor)"; rc=$?
check "doctor low free space exits 1" [ "$rc" -eq 1 ]
check "doctor low free space explains" grep -qi 'free' <<<"$out"
out="$(FAKE_DF_FREE_KB=0 run_doctor)"; rc=$?
check "doctor zero free space exits 1" [ "$rc" -eq 1 ]
check "doctor zero free space explains" grep -qi 'free' <<<"$out"
cleanup

echo
echo "passed: $PASS  failed: $FAIL"
if [ "$FAIL" -gt 0 ]; then
    printf '  failed: %s\n' "${FAILED[@]}"
    exit 1
fi
exit 0
