#!/usr/bin/env bash
# 2026 machiner opencode
# Prove task 10's manifest-backed sync and task 12's no-clobber welcome runner:
#   * fresh install / pre-manifest adoption / local preservation
#   * unchanged rerun is a true no-op (no backups, no touches, no metadata churn)
#   * user edits survive reruns and kit updates; collisions warn
#   * kit updates backup/replace only untouched files (content or mode changes)
#   * new kit files install; removed kit files leave user copies alone and prune
#   * only-new-bin-script leaves every existing user file untouched
#   * filenames with spaces and dotfile scripts work
set -Eeuo pipefail

DORIS_SRC="${DORIS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/doris-user-restore.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "  ok: $*"; }
ME="$(id -un)"
HOST="$(hostname)"

kit="$tmp/kit"
home="$tmp/home"
stub="$tmp/stub"
mkdir -p "$kit/tasks/user" "$kit/config/openbox" "$kit/home" \
         "$kit/bin" "$kit/tools" "$kit/local/share/scripts/Category" \
         "$kit/Pictures/backgrounds" "$home" "$stub"
cp "$DORIS_SRC/lib.sh" "$kit/"
cp "$DORIS_SRC/tasks/user/10-config.sh" "$kit/tasks/user/"
cp "$DORIS_SRC/tasks/user/12-welcome.sh" "$kit/tasks/user/"

printf 'user=$USER\nhost=$HOSTNAME\nversion=1\n' > "$kit/config/app.conf"
printf '#!/bin/sh\n(sleep 10s && exec $HOME/bin/doris-welcome) &\n' > "$kit/config/openbox/autostart"
printf '# kit bashrc v1\n' > "$kit/home/.bashrc"
printf '# kit profile v1\n' > "$kit/home/.profile"
printf 'old-v1\n' > "$kit/home/.obsolete"
printf 'spaces-v1\n' > "$kit/home/file with spaces.txt"
printf '#!/bin/sh\necho kit-v1\n' > "$kit/bin/tool"
chmod 755 "$kit/bin/tool"
printf '#!/bin/sh\necho welcome-v1\n' > "$kit/bin/doris-welcome"
chmod 755 "$kit/bin/doris-welcome"
printf 'mode-v1\n' > "$kit/bin/modefile"
chmod 755 "$kit/bin/modefile"
printf '#!/bin/sh\necho "Welcome fixture"\n' > "$kit/tools/mkwelcome.sh"
chmod 755 "$kit/tools/mkwelcome.sh"
printf 'helper-v1\n' > "$kit/local/share/scripts/.helper"
printf '#!/bin/sh\necho script-v1\n' > "$kit/local/share/scripts/Category/run.sh"
chmod 755 "$kit/local/share/scripts/Category/run.sh"
printf 'image-v1\n' > "$kit/Pictures/backgrounds/one.jpg"

# Pre-manifest state: one file matches the kit (adopt), one differs (keep local).
printf '# preexisting custom bashrc\n' > "$home/.bashrc"
printf '# kit profile v1\n' > "$home/.profile"

cat > "$stub/crontab" <<'STUB'
#!/bin/sh
if [ "${1:-}" = "-l" ]; then
    [ -f "${FAKE_CRONTAB:?}" ] && cat "$FAKE_CRONTAB" || exit 1
else
    cat > "${FAKE_CRONTAB:?}"
fi
STUB
printf '#!/bin/sh\nexit 0\n' > "$stub/thunar"
cat > "$stub/xdg-mime" <<'STUB'
#!/bin/sh
case "${1:-}" in
    query)
        [ "${3:-}" = "inode/directory" ] || exit 2
        [ -f "${FAKE_XDG_MIME:?}" ] && cat "$FAKE_XDG_MIME" || true
        ;;
    default)
        printf '%s\n' "${2:-}" > "${FAKE_XDG_MIME:?}"
        ;;
    *)
        exit 2
        ;;
esac
STUB
printf '#!/bin/sh\nexit 0\n' > "$stub/xdg-user-dirs-update"
chmod +x "$stub"/*

run10() {
    PATH="$stub:$PATH" DORIS_DIR="$kit" DORIS_TEST_HOME="$home" \
        FAKE_CRONTAB="$tmp/crontab" FAKE_XDG_MIME="$tmp/xdg-mime-default" \
        bash "$kit/tasks/user/10-config.sh" >"$tmp/run.log" 2>&1
}
run12() {
    PATH="$stub:$PATH" DORIS_DIR="$kit" DORIS_TEST_HOME="$home" \
        bash "$kit/tasks/user/12-welcome.sh" >"$tmp/run12.log" 2>&1
}
backup_archive_count() {
    find "$kit/backups" -maxdepth 1 -type f -name '*.tar.gz' 2>/dev/null | wc -l
}
user_backup_entries() {
    local f
    for f in "$kit"/backups/*.tar.gz; do
        [[ -f "$f" ]] || continue
        tar -tzf "$f" 2>/dev/null || true
    done | grep '/home/' || true
}
snapshot_user_files() {
    (cd "$home" && find . -type f ! -path './.config/doris/installed-files.tsv' -print0 |
        sort -z | while IFS= read -r -d '' f; do
            printf '%s %s %s\n' "$f" "$(stat -c %a "$f")" "$(sha256sum "$f" | awk '{print $1}')"
        done)
}

# 1. first run: pre-manifest adoption + local preservation; fresh install
run10 || fail "first run failed: $(cat "$tmp/run.log")"
[[ "$(cat "$home/.config/app.conf")" == "user=$ME"$'\n'"host=$HOST"$'\n'"version=1" ]] \
    || fail "config tokens not rendered: $(cat "$home/.config/app.conf")"
[[ "$(cat "$home/.bashrc")" == "# preexisting custom bashrc" ]] \
    || fail "pre-manifest custom .bashrc was clobbered"
[[ "$(cat "$home/.profile")" == "# kit profile v1" ]] \
    || fail "pre-manifest matching .profile was not in place"
[[ -x "$home/bin/tool" && -x "$home/bin/doris-welcome" && -x "$home/bin/modefile" ]] \
    || fail "bin files lost executable mode"
[[ -x "$home/.local/share/scripts/Category/run.sh" ]] || fail "script not executable"
[[ -f "$home/.local/share/scripts/.helper" ]] || fail "dotfile script helper not installed"
[[ -f "$home/.config/doris/installed-files.tsv" ]] || fail "manifest missing"
grep -q $'^\\.bashrc\tlocal:' "$home/.config/doris/installed-files.tsv" \
    || fail "pre-manifest local file not recorded as local"
grep -q $'^\\.profile\t' "$home/.config/doris/installed-files.tsv" \
    || fail "pre-manifest matching file was not adopted"
[[ -z "$(user_backup_entries)" ]] || fail "first run unexpectedly backed up user files"
[[ "$(backup_archive_count)" -eq 0 ]] || fail "first run unexpectedly created a backup archive"
grep -q 'Existing file differs from kit - kept as local: ~/.bashrc' "$tmp/run.log" \
    || fail "missing first-run local warning: $(cat "$tmp/run.log")"
grep -q 'kept as local: ~/.profile' "$tmp/run.log" \
    && fail "matched pre-manifest file was treated as local"
ok "first run installs fresh files, adopts matching existing ones, keeps differing ones local"

# 1b. task 12 must not overwrite a user-edited doris-welcome (task 10 owns bin updates)
printf '#!/bin/sh\necho my-welcome\n' > "$home/bin/doris-welcome"
run12 || fail "task 12 run failed: $(cat "$tmp/run12.log")"
welcome_mtime="$(stat -c %Y "$home/.config/doris/welcome.txt")"
[[ "$(cat "$home/bin/doris-welcome")" == '#!/bin/sh'$'\n''echo my-welcome' ]] \
    || fail "task 12 overwrote user-edited doris-welcome: $(cat "$home/bin/doris-welcome")"
grep -q 'fallback; task 10 owns updates' "$tmp/run12.log" \
    && fail "task 12 installed fallback even though doris-welcome existed"
grep -q '/home/bin/doris-welcome' <<<"$(user_backup_entries)" \
    && fail "task 12 backed up user-edited doris-welcome"
ok "task 12 preserves an existing/user-edited ~/bin/doris-welcome"

# 1c. Once the welcome has been shown, task 12 must not re-arm autostart if removed.
mkdir -p "$home/.config/doris"
: > "$home/.config/doris/welcome-shown"
grep -v 'doris-welcome' "$home/.config/openbox/autostart" > "$tmp/autostart.nowelcome"
cp -a "$tmp/autostart.nowelcome" "$home/.config/openbox/autostart"
ok "simulated shown welcome marker; user removed autostart line"

# 2. rerun unchanged: true no-op, no repeated warnings, no metadata churn
before_snapshot="$(snapshot_user_files)"
before_manifest="$(cat "$home/.config/doris/installed-files.tsv")"
before_mtime="$(stat -c %Y "$home/.bashrc")"
sleep 1
run10 || fail "second run failed: $(cat "$tmp/run.log")"
[[ "$(snapshot_user_files)" == "$before_snapshot" ]] || fail "unchanged rerun changed user files"
[[ "$(cat "$home/.config/doris/installed-files.tsv")" == "$before_manifest" ]] \
    || fail "unchanged rerun changed manifest"
[[ "$(stat -c %Y "$home/.bashrc")" == "$before_mtime" ]] || fail "unchanged rerun touched .bashrc mtime"
[[ -z "$(user_backup_entries)" ]] || fail "unchanged rerun backed up user files"
[[ "$(backup_archive_count)" -eq 0 ]] || fail "unchanged rerun created a backup archive"
grep -q '0 installed, 0 updated' "$tmp/run.log" || fail "rerun was not a no-op: $(cat "$tmp/run.log")"
grep -qE 'Locally modified|kept as local' "$tmp/run.log" \
    && fail "rerun repeated a local-file warning: $(cat "$tmp/run.log")"
ok "unchanged rerun skips everything with no backups, touches, or repeated warnings"

# 3. user edits (content and mode) are preserved without noise; user non-exec files stay so
printf '# user custom profile\n' > "$home/.profile"
printf 'local note\n' > "$home/bin/local-note"
chmod 644 "$home/bin/local-note"
chmod 600 "$home/Pictures/backgrounds/one.jpg"
run10 || fail "user-edit run failed: $(cat "$tmp/run.log")"
[[ "$(cat "$home/.profile")" == "# user custom profile" ]] || fail "user-edited .profile clobbered"
[[ "$(stat -c %a "$home/bin/local-note")" == "644" ]] \
    || fail "unchanged rerun chmod-ed a user non-executable file in ~/bin"
[[ "$(stat -c %a "$home/Pictures/backgrounds/one.jpg")" == "600" ]] \
    || fail "user chmod on a DORiS-managed file was not preserved"
[[ -z "$(user_backup_entries)" ]] || fail "user-edited file was backed up unnecessarily"
[[ "$(backup_archive_count)" -eq 0 ]] || fail "user-edit rerun created a backup archive"
grep -qE 'Locally modified|kept as local' "$tmp/run.log" \
    && fail "warned about local edit when kit copy did not change: $(cat "$tmp/run.log")"
ok "user content/mode edits are preserved; kit permissions enforced only on kit files"

# 4. kit update: untouched files updated with backups (content + mode),
#    new files installed; user edits preserved and warned when kit also changed.
sleep 1
printf 'user=$USER\nhost=$HOSTNAME\nversion=2\n' > "$kit/config/app.conf"
printf '#!/bin/sh\necho kit-v2\n' > "$kit/bin/tool"
printf '#!/bin/sh\necho new-tool\n' > "$kit/bin/newtool"
chmod 755 "$kit/bin/newtool"
chmod 700 "$kit/bin/modefile"
printf '#!/bin/sh\necho welcome-v2\n' > "$kit/bin/doris-welcome"
printf '# kit bashrc v2\n' > "$kit/home/.bashrc"
printf '# kit profile v2\n' > "$kit/home/.profile"
printf 'user=$USER\nnew=1\n' > "$kit/config/new.conf"
run10 || fail "kit-update run failed: $(cat "$tmp/run.log")"
[[ "$(grep -c '^version=2$' "$home/.config/app.conf")" -eq 1 ]] \
    || fail "changed kit config was not updated"
grep -q 'echo kit-v2' "$home/bin/tool" || fail "changed bin tool was not updated"
[[ -x "$home/bin/newtool" ]] || fail "new bin tool was not installed/executable"
[[ "$(stat -c %a "$home/bin/modefile")" == "700" ]] \
    || fail "mode-only kit change was not applied"
[[ "$(cat "$home/.config/new.conf")" == "user=$ME"$'\n'"new=1" ]] \
    || fail "new config not rendered: $(cat "$home/.config/new.conf")"
[[ "$(cat "$home/.bashrc")" == "# preexisting custom bashrc" ]] \
    || fail "pre-manifest local .bashrc was overwritten by kit update"
[[ "$(cat "$home/.profile")" == "# user custom profile" ]] \
    || fail "user-edited .profile overwritten by kit update"
[[ "$(cat "$home/bin/doris-welcome")" == '#!/bin/sh'$'\n''echo my-welcome' ]] \
    || fail "user-edited doris-welcome overwritten by kit update"
grep -q 'Locally modified - left alone (kit also changed): ~/.profile' "$tmp/run.log" \
    || fail "no warning when kit also changed user-edited .profile: $(cat "$tmp/run.log")"
grep -q 'Locally modified - left alone (kit also changed): ~/bin/doris-welcome' "$tmp/run.log" \
    || fail "no warning when kit also changed user-edited doris-welcome: $(cat "$tmp/run.log")"
grep -q 'Locally modified.*~/.bashrc' "$tmp/run.log" \
    && fail "local pre-manifest file was wrongly reported as manifest-owned"
tar_list="$(user_backup_entries)"
grep -q 'app.conf' <<<"$tar_list" || fail "updated config was not backed up"
grep -q 'bin/tool' <<<"$tar_list" || fail "updated bin tool was not backed up"
grep -q 'bin/modefile' <<<"$tar_list" || fail "mode-updated bin file was not backed up"
for protected in '\.bashrc' '\.profile' 'bin/doris-welcome' 'bin/local-note'; do
    if grep -qE "$protected" <<<"$tar_list"; then
        fail "user-edited/local file was backed up: $protected"
    fi
done
grep -q '0 installed, 0 updated' "$tmp/run.log" && fail "kit update reported no changes"
run12 || fail "task 12 post-update run failed: $(cat "$tmp/run12.log")"
[[ "$(cat "$home/bin/doris-welcome")" == '#!/bin/sh'$'\n''echo my-welcome' ]] \
    || fail "task 12 overwrote preserved doris-welcome after kit update"
[[ "$(stat -c %Y "$home/.config/doris/welcome.txt")" == "$welcome_mtime" ]] \
    || fail "task 12 rewrote unchanged welcome.txt on rerun"
grep -q 'Welcome text unchanged' "$tmp/run12.log" \
    || fail "task 12 did not report unchanged welcome text: $(cat "$tmp/run12.log")"
grep -q 'doris-welcome' "$home/.config/openbox/autostart" \
    && fail "task 12 re-armed welcome autostart after marker existed"
grep -q 'Welcome already shown - autostart not re-armed' "$tmp/run12.log" \
    || fail "task 12 did not report marker-respecting autostart skip: $(cat "$tmp/run12.log")"
printf '#!/bin/sh\necho "Welcome updated from pull"\n' > "$kit/tools/mkwelcome.sh"
chmod 755 "$kit/tools/mkwelcome.sh"
run12 || fail "task 12 pull-refresh run failed: $(cat "$tmp/run12.log")"
grep -q 'Welcome updated from pull' "$home/.config/doris/welcome.txt" \
    || fail "task 12 did not refresh changed welcome.txt after pull"
grep -q 'doris-welcome' "$home/.config/openbox/autostart" \
    && fail "task 12 re-armed autostart while refreshing welcome text"
[[ -f "$home/.config/doris/welcome-shown" ]] || fail "pull refresh removed welcome marker"
ok "kit updates backup/replace untouched content+mode changes, install new files, preserve local edits"

# 5. removed kit files leave user copies alone and prune manifest; spaces work
rm -f "$kit/home/.obsolete"
printf 'spaces-v2\n' > "$kit/home/file with spaces.txt"
run10 || fail "removal/space run failed: $(cat "$tmp/run.log")"
[[ "$(cat "$home/.obsolete")" == "old-v1" ]] || fail "removed kit file's user copy was deleted"
grep -q '^\.obsolete' "$home/.config/doris/installed-files.tsv" \
    && fail "removed kit file was not pruned from manifest"
[[ "$(cat "$home/file with spaces.txt")" == "spaces-v2" ]] \
    || fail "filename with spaces was not updated"
grep -q 'file with spaces.txt' <<<"$(user_backup_entries)" \
    || fail "filename with spaces was not backed up on update"
ok "removed kit files leave user copies alone and prune; filenames with spaces update safely"

# 6. only a new bin script added: no existing user file changes, no backups
sleep 1
before_snapshot="$(snapshot_user_files)"
before_entries="$(user_backup_entries)"
before_archives="$(backup_archive_count)"
printf '#!/bin/sh\necho brand-new\n' > "$kit/bin/brandnew"
chmod 755 "$kit/bin/brandnew"
run10 || fail "only-new-script run failed: $(cat "$tmp/run.log")"
[[ -x "$home/bin/brandnew" ]] || fail "new bin script was not installed/executable"
after_only_new="$(snapshot_user_files | grep -v '^\./bin/brandnew ')"
if [[ "$after_only_new" != "$before_snapshot" ]]; then
    diff <(printf '%s\n' "$before_snapshot") <(printf '%s\n' "$after_only_new") >&2 || true
    fail "only-new-script run changed an existing user file"
fi
[[ "$(user_backup_entries)" == "$before_entries" ]] \
    || fail "only-new-script run created a user backup"
[[ "$(backup_archive_count)" == "$before_archives" ]] \
    || fail "only-new-script run created a backup archive"
grep -q '1 installed, 0 updated' "$tmp/run.log" \
    || fail "only-new-script run did not report exactly one install: $(cat "$tmp/run.log")"
ok "adding one bin script changes only that script (no existing user file touched)"

# 7. missing file is reinstalled
before_entries="$(user_backup_entries)"
before_archives="$(backup_archive_count)"
rm -f "$home/bin/tool"
run10 || fail "missing-file run failed: $(cat "$tmp/run.log")"
[[ -x "$home/bin/tool" ]] || fail "deleted bin/tool was not reinstalled"
[[ "$(user_backup_entries)" == "$before_entries" ]] \
    || fail "reinstalling a missing file created a backup"
[[ "$(backup_archive_count)" == "$before_archives" ]] \
    || fail "reinstalling a missing file created a backup archive"
ok "missing restored file is reinstalled"

# 8. real doris-welcome: marker is claimed when shown, not when dismissed;
#    later launcher calls after a pull/welcome.txt refresh never show again.
welcome_home="$tmp/welcome-home"
welcome_stub="$tmp/welcome-stub"
mkdir -p "$welcome_home/.config/doris" "$welcome_stub"
printf 'SHOW ONCE WELCOME\n' > "$welcome_home/.config/doris/welcome.txt"
mkfifo "$tmp/welcome-fifo"
exec 3<> "$tmp/welcome-fifo"
HOME="$welcome_home" PATH="$welcome_stub:$PATH" \
    bash "$DORIS_SRC/bin/doris-welcome" --run <&3 >"$tmp/welcome-first.out" 2>&1 &
welcome_pid=$!
shown=false
for _ in {1..100}; do
    if [[ -f "$welcome_home/.config/doris/welcome-shown" ]]; then
        shown=true
        break
    fi
    sleep 0.05
done
kill "$welcome_pid" 2>/dev/null || true
wait "$welcome_pid" 2>/dev/null || true
exec 3>&-
[[ "$shown" == true ]] || fail "welcome marker was not claimed before dismissal"
cat > "$welcome_stub/alacritty" <<'STUB'
#!/bin/sh
printf 'called\n' >> "${WELCOME_STUB_LOG:?}"
shift 2
exec "$@"
STUB
chmod +x "$welcome_stub/alacritty"
printf 'UPDATED AFTER PULL\n' > "$welcome_home/.config/doris/welcome.txt"
: > "$tmp/welcome-stub.log"
HOME="$welcome_home" PATH="$welcome_stub:$PATH" WELCOME_STUB_LOG="$tmp/welcome-stub.log" \
    bash "$DORIS_SRC/bin/doris-welcome" >"$tmp/welcome-second.out" 2>&1 \
    || fail "second welcome launcher call failed"
[[ ! -s "$tmp/welcome-stub.log" ]] || fail "welcome re-launched after marker existed"
[[ ! -s "$tmp/welcome-second.out" ]] || fail "welcome printed on second call"
grep -q 'UPDATED AFTER PULL' "$welcome_home/.config/doris/welcome.txt" \
    || fail "pull-refreshed welcome text was lost"
ok "doris-welcome claims marker before dismissal and never re-shows after pull refresh"

echo "user restore selftest OK"
