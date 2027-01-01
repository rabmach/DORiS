#!/usr/bin/env bash
# 2026 machiner opencode
### part of the DORiS suite of goodness - debian openbox restoration script(s) - 2026
### runtime-selftest.sh - prove runner promises in a throwaway kit + HOME.
###
### Non-destructive: copies the runners/tasks into mktemp, never touches the
### real HOME or the live kit's logs/backups. Checks: dry-run changes nothing
### (user and root paths), --only/--skip/--ask, second-user --user, backup ->
### archive -> restore (file, dotfile, directory), failure injection (network,
### apt fallback, exit-1/exit-2 hard stop), DNS fallback, task 13 lockd cron
### add/idempotence, and gendoc.
set -Euo pipefail

DORIS_SRC="${DORIS_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/doris-runtime-selftest.XXXXXX")
ROOT_SENTINEL=""
cleanup() {
    set +e
    if [[ -n "${ROOT_SENTINEL:-}" && -e "$ROOT_SENTINEL" ]]; then
        if [[ "$(id -u)" -eq 0 ]]; then rm -f "$ROOT_SENTINEL"
        else sudo -n rm -f "$ROOT_SENTINEL" 2>/dev/null || true; fi
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT

fail() { echo "FAIL: $*"; exit 1; }
ok() { echo "  ok: $*"; }

if [[ "$(id -u)" -eq 0 ]]; then
    TEST_USER="${SUDO_USER:-$(stat -c %U "$DORIS_SRC/restore.sh" 2>/dev/null || id -un)}"
else
    TEST_USER="$(id -un)"
fi

kit="$tmp/kit"
home="$tmp/home"
mkdir -p "$kit/tasks/system" "$kit/tasks/user" "$kit/tools" "$kit/docs" "$kit/bin" "$home"
cp "$DORIS_SRC/restore.sh" "$DORIS_SRC/user-setup.sh" "$DORIS_SRC/lib.sh" "$kit/"
cp "$DORIS_SRC"/tasks/system/*.sh "$kit/tasks/system/"
cp "$DORIS_SRC"/tasks/user/*.sh "$kit/tasks/user/"
[[ -f "$DORIS_SRC/tools/gendoc.sh" ]] && cp "$DORIS_SRC/tools/gendoc.sh" "$kit/tools/" || true
[[ -f "$DORIS_SRC/docs/02-creed.md" ]] && cp "$DORIS_SRC/docs/02-creed.md" "$kit/docs/" || true
chmod +x "$kit/restore.sh" "$kit/user-setup.sh"

# Keep test invocations short and consistent; override per-case when needed.
export DORIS_DIR="$kit"
export DORIS_TEST_HOME="$home"
export SUDO_USER="$TEST_USER"

snapshot_home() { (cd "$home" && find . -printf '%P %m %s\n' 2>/dev/null | sort); }
SENTINEL_UNSET=false
if [[ "$(id -u)" -ne 0 ]] && ! { command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; }; then
    SENTINEL_UNSET=true
fi

# ── 1. dry-run is side-effect-free for both runners ──────────
before=$(snapshot_home)
if ! "$kit/restore.sh" --dry-run >"$tmp/restore-dry.out" 2>&1; then
    fail "restore.sh --dry-run failed: $(cat "$tmp/restore-dry.out")"
fi
after=$(snapshot_home)
[[ "$before" == "$after" ]] || fail "restore.sh --dry-run changed the fake HOME"
[[ ! -e "$kit/restore.log" && ! -e "$kit/restore-errors.log" && ! -e "$kit/backups" ]] \
    || fail "restore.sh --dry-run created logs/backups in the kit"
grep -q 'DRY RUN MODE' "$tmp/restore-dry.out" \
    && grep -q '\[DRY-RUN\] Would run: 00-check' "$tmp/restore-dry.out" \
    || fail "restore.sh --dry-run output incomplete"
ok "restore.sh --dry-run: no logs/backups/HOME changes"

if ! "$kit/user-setup.sh" --dry-run >"$tmp/user-dry.out" 2>&1; then
    fail "user-setup.sh --dry-run failed: $(cat "$tmp/user-dry.out")"
fi
after=$(snapshot_home)
[[ "$before" == "$after" ]] || fail "user-setup.sh --dry-run changed the fake HOME"
[[ ! -e "$kit/restore.log" && ! -e "$kit/restore-errors.log" && ! -e "$kit/backups" ]] \
    || fail "user-setup.sh --dry-run created logs/backups in the kit"
grep -q '\[DRY-RUN\] Would run: 10-config' "$tmp/user-dry.out" \
    || fail "user-setup.sh --dry-run output incomplete"
ok "user-setup.sh --dry-run: no logs/backups/HOME changes"

# root dry-run must not settle ownership either (when root/sudo is available)
if [[ "$TEST_USER" != "root" && "$SENTINEL_UNSET" == false ]]; then
    root_home="$tmp/root-home"
    mkdir -p "$root_home"
    ROOT_SENTINEL="$root_home/root-owned-sentinel"
    if [[ "$(id -u)" -eq 0 ]]; then
        touch "$ROOT_SENTINEL"
        env DORIS_TEST_HOME="$root_home" "$kit/user-setup.sh" --dry-run >"$tmp/root-user-dry.out" 2>&1 || true
        env DORIS_TEST_HOME="$root_home" "$kit/restore.sh" --dry-run >"$tmp/root-sys-dry.out" 2>&1 || true
    else
        sudo -n touch "$ROOT_SENTINEL"
        sudo -n env DORIS_DIR="$kit" DORIS_TEST_HOME="$root_home" SUDO_USER="$TEST_USER" \
            "$kit/user-setup.sh" --dry-run >"$tmp/root-user-dry.out" 2>&1 || true
        sudo -n env DORIS_DIR="$kit" DORIS_TEST_HOME="$root_home" SUDO_USER="$TEST_USER" \
            "$kit/restore.sh" --dry-run >"$tmp/root-sys-dry.out" 2>&1 || true
    fi
    [[ "$(stat -c %U "$ROOT_SENTINEL" 2>/dev/null)" == "root" ]] \
        || fail "root dry-run chowned the fake HOME"
    [[ ! -e "$kit/restore.log" && ! -e "$kit/restore-errors.log" && ! -e "$kit/backups" ]] \
        || fail "root dry-run created logs/backups in the kit"
    ok "root dry-run leaves ownership, logs, backups untouched"
else
    echo "  skip: root dry-run ownership check (no passwordless sudo or TEST_USER=root)"
fi

# ── 2. --only / --skip selection and --ask decline/accept ─────
"$kit/restore.sh" --dry-run --only 03 >"$tmp/only03.out" 2>&1 \
    || fail "restore --only 03 failed"
grep -q 'Would run: 03-packages' "$tmp/only03.out" \
    && ! grep -q 'Would run: 00-check' "$tmp/only03.out" \
    && grep -q 'Would run: 1' "$tmp/only03.out" \
    || fail "--only 03 selection wrong: $(cat "$tmp/only03.out")"

"$kit/restore.sh" --dry-run --skip 05 >"$tmp/skip05.out" 2>&1 \
    || fail "restore --skip 05 failed"
grep -q 'Would run: 00-check' "$tmp/skip05.out" \
    && ! grep -q 'Would run: 05-hardening' "$tmp/skip05.out" \
    && ! grep -q 'Would run: 05-tweaks' "$tmp/skip05.out" \
    || fail "--skip 05 selection wrong: $(cat "$tmp/skip05.out")"

"$kit/restore.sh" --dry-run --skip 05 --skip 02 >"$tmp/skip-multi.out" 2>&1 \
    || fail "restore --skip 05 --skip 02 failed"
grep -q 'Would run: 00-check' "$tmp/skip-multi.out" \
    && ! grep -q 'Would run: 02-repos' "$tmp/skip-multi.out" \
    && ! grep -q 'Would run: 05-hardening' "$tmp/skip-multi.out" \
    && grep -q 'Would run: 03-packages' "$tmp/skip-multi.out" \
    || fail "repeated --skip selection wrong: $(cat "$tmp/skip-multi.out")"

"$kit/user-setup.sh" --dry-run --only 13 >"$tmp/uonly13.out" 2>&1 \
    || fail "user-setup --only 13 failed"
grep -q 'Would run: 13-lockd' "$tmp/uonly13.out" \
    && ! grep -q 'Would run: 10-config' "$tmp/uonly13.out" \
    || fail "user-setup --only 13 wrong: $(cat "$tmp/uonly13.out")"
ok "--only / repeated --skip selection"

# second-user --user path: root dry-run for an existing non-root account,
# or non-root rejection of --user when no sudo is available.
other_user=""
for u in nobody daemon; do
    if getent passwd "$u" >/dev/null 2>&1; then other_user="$u"; break; fi
done
if [[ -n "$other_user" && "$(id -u)" -eq 0 ]]; then
    other_home="$tmp/other-home"; mkdir -p "$other_home"
    env DORIS_TEST_HOME="$other_home" "$kit/user-setup.sh" --user "$other_user" --dry-run >"$tmp/other-user.out" 2>&1 \
        || fail "user-setup --user $other_user --dry-run failed: $(cat "$tmp/other-user.out")"
    grep -q "User: $other_user" "$tmp/other-user.out" \
        && grep -qF "Home: $other_home" "$tmp/other-user.out" \
        && [[ -z "$(ls -A "$other_home")" ]] \
        || fail "--user dry-run did not target $other_user in the test home"
    ok "user-setup --user targets the requested account (dry-run)"
elif [[ -n "$other_user" && "$SENTINEL_UNSET" == false ]]; then
    other_home="$tmp/other-home"; mkdir -p "$other_home"
    sudo -n env DORIS_DIR="$kit" DORIS_TEST_HOME="$other_home" \
        "$kit/user-setup.sh" --user "$other_user" --dry-run >"$tmp/other-user.out" 2>&1 \
        || fail "user-setup --user $other_user --dry-run failed: $(cat "$tmp/other-user.out")"
    grep -q "User: $other_user" "$tmp/other-user.out" \
        && grep -qF "Home: $other_home" "$tmp/other-user.out" \
        && [[ -z "$(ls -A "$other_home")" ]] \
        || fail "--user dry-run did not target $other_user in the test home"
    ok "user-setup --user targets the requested account (dry-run)"
else
    if "$kit/user-setup.sh" --user bob --dry-run >"$tmp/other-user.out" 2>&1; then
        fail "non-root user-setup --user should be rejected"
    fi
    grep -q -- '--user needs root' "$tmp/other-user.out" \
        || fail "non-root --user rejection message wrong"
    ok "user-setup --user rejected without root (no sudo available)"
fi

cat > "$kit/tasks/system/99-dummy.sh" <<'EOF'
#!/usr/bin/env bash
touch "$DORIS_DIR/dummy-ran"
exit 0
EOF
chmod +x "$kit/tasks/system/99-dummy.sh"
rm -f "$kit/dummy-ran"
printf 'n\n' | "$kit/restore.sh" --only 99 --ask >"$tmp/ask-no.out" 2>&1 \
    || fail "restore --ask decline failed"
grep -q 'Skipping task 99-dummy' "$tmp/ask-no.out" && [[ ! -e "$kit/dummy-ran" ]] \
    || fail "--ask decline still ran the task"
printf 'y\n' | "$kit/restore.sh" --only 99 --ask >"$tmp/ask-yes.out" 2>&1 \
    || fail "restore --ask accept failed"
[[ -e "$kit/dummy-ran" ]] || fail "--ask accept did not run the task"
rm -f "$kit/tasks/system/99-dummy.sh" "$kit/dummy-ran"
ok "--ask decline/accept"

# ── 3. backup -> archive -> restore roundtrip ────────────────
bhome="$tmp/backup-home"
mkdir -p "$bhome/subdir"
printf 'hello backup\n' > "$bhome/hello.txt"
printf 'dot backup\n' > "$bhome/.dotfile"
printf 'dir backup\n' > "$bhome/subdir/inner.txt"
chmod 640 "$bhome/hello.txt"
chmod 600 "$bhome/.dotfile"
chmod 750 "$bhome/subdir"
chmod 640 "$bhome/subdir/inner.txt"
if ! env DORIS_TEST_HOME="$bhome" bash -c '
    source "$DORIS_DIR/lib.sh"
    backup_file "$CURRENT_HOME/hello.txt"
    backup_file "$CURRENT_HOME/.dotfile"
    backup_file "$CURRENT_HOME/subdir"
    zip_backups
' >"$tmp/backup.out" 2>&1; then
    fail "backup roundtrip setup failed: $(cat "$tmp/backup.out")"
fi
archive=$(ls -1t "$kit/backups/"*.tar.gz 2>/dev/null | head -1 || true)
[[ -n "$archive" && -s "$archive" ]] || fail "backup archive missing"
mkdir -p "$tmp/unpack"
tar -xzf "$archive" -C "$tmp/unpack" || fail "backup archive unreadable"
restored_hello=$(find "$tmp/unpack" -name 'hello.txt' -print -quit)
restored_dotfile=$(find "$tmp/unpack" -name '.dotfile' -print -quit)
restored_inner=$(find "$tmp/unpack" -name 'inner.txt' -print -quit)
restored_dir=$(dirname "$restored_inner")
[[ -n "$restored_hello" && -n "$restored_dotfile" && -n "$restored_inner" ]] \
    || fail "backup archive missing files"
cmp -s "$bhome/hello.txt" "$restored_hello" \
    && cmp -s "$bhome/.dotfile" "$restored_dotfile" \
    && cmp -s "$bhome/subdir/inner.txt" "$restored_inner" \
    || fail "restored backup content differs"
[[ "$(stat -c %a "$restored_hello")" == "640" \
    && "$(stat -c %a "$restored_dotfile")" == "600" \
    && "$(stat -c %a "$restored_dir")" == "750" \
    && "$(stat -c %a "$restored_inner")" == "640" ]] \
    || fail "restored backup permissions differ"
ok "backup -> archive -> restore roundtrip (file + dotfile + directory + permissions)"

# ── 4. failure injection: network, apt fallback, task stop codes ──
rm -f "$kit/restore.log" "$kit/restore-errors.log"
net_bin="$tmp/net-fail-bin"
mkdir -p "$net_bin"
printf '#!/bin/sh\nexit 1\n' > "$net_bin/timeout"
printf '#!/bin/sh\nexit 0\n' > "$net_bin/sleep"
chmod +x "$net_bin/timeout" "$net_bin/sleep"
rc=0
env PATH="$net_bin:$PATH" bash -c 'source "$DORIS_DIR/lib.sh"; require_network' \
    >"$tmp/net-fail.out" 2>&1 || rc=$?
[[ "$rc" -eq 2 ]] \
    && grep -q 'No network connectivity' "$tmp/net-fail.out" \
    && grep -q 'cannot continue without networking' "$tmp/net-fail.out" \
    || fail "network failure path wrong: rc=$rc $(cat "$tmp/net-fail.out")"

apt_bin="$tmp/apt-bin"
mkdir -p "$apt_bin"
cat > "$apt_bin/sudo" <<'EOF'
#!/bin/sh
exec "$@"
EOF
cat > "$apt_bin/dpkg-query" <<'EOF'
#!/bin/sh
exit 1
EOF
cat > "$apt_bin/apt-get" <<'EOF'
#!/bin/sh
case " $* " in *" update "*) exit 0 ;; esac
case " $* " in *" -f "*) exit 0 ;; esac
pkgs=""
seen=0
for a in "$@"; do
  case "$a" in
    install|--no-install-recommends|-y) continue ;;
  esac
  [ "$seen" = 1 ] && pkgs="$pkgs $a"
  [ "$a" = "install" ] && seen=1
done
# Simpler/correct token pass: collect package names after install
pkgs=""
after_install=0
for a in "$@"; do
  if [ "$after_install" = 1 ]; then
    case "$a" in -*) ;; *) pkgs="$pkgs $a" ;; esac
  fi
  [ "$a" = "install" ] && after_install=1
done
set -- $pkgs
[ "$#" -ge 2 ] && exit 1
[ "${1:-}" = "pkg1" ] && exit 0
exit 1
EOF
chmod +x "$apt_bin/sudo" "$apt_bin/dpkg-query" "$apt_bin/apt-get"
rc=0
env PATH="$apt_bin:$PATH" bash -c 'source "$DORIS_DIR/lib.sh"; apt_install pkg1 pkg2' \
    >"$tmp/apt-fallback.out" 2>&1 || rc=$?
[[ "$rc" -ne 0 ]] \
    && grep -q 'Bulk install had failures' "$tmp/apt-fallback.out" \
    && grep -q 'installed: pkg1' "$tmp/apt-fallback.out" \
    && grep -q 'failed to install: pkg2' "$tmp/apt-fallback.out" \
    && grep -q 'Unresolved packages: pkg2' "$tmp/apt-fallback.out" \
    || fail "apt bulk fallback wrong: rc=$rc $(cat "$tmp/apt-fallback.out")"

rm -f "$kit/restore.log" "$kit/restore-errors.log"
mkdir -p "$kit/failtasks"
printf '#!/usr/bin/env bash\nexit 0\n' > "$kit/failtasks/01-ok.sh"
printf '#!/usr/bin/env bash\nexit 1\n' > "$kit/failtasks/02-soft.sh"
printf '#!/usr/bin/env bash\nexit 2\n' > "$kit/failtasks/03-hard.sh"
printf '#!/usr/bin/env bash\ntouch "$DORIS_DIR/never-ran"\n' > "$kit/failtasks/04-never.sh"
chmod +x "$kit/failtasks"/*.sh
rm -f "$kit/never-ran"
rc=0
bash -c 'source "$DORIS_DIR/lib.sh"; DRY_RUN=false; ASK=false; ONLY_TASK=""; SKIP_TASKS=(); run_tasks "$DORIS_DIR/failtasks"' \
    >"$tmp/failtasks.out" 2>&1 || rc=$?
[[ "$rc" -eq 1 ]] \
    && grep -q 'Tasks:   3' "$tmp/failtasks.out" \
    && grep -q 'Passed:  1' "$tmp/failtasks.out" \
    && grep -q 'Failed:  2' "$tmp/failtasks.out" \
    && grep -q '02-soft' "$tmp/failtasks.out" \
    && grep -q '03-hard(HARD-STOP)' "$tmp/failtasks.out" \
    && grep -q 'Errors:  2' "$tmp/failtasks.out" \
    && grep -q 'HARD STOP - remaining tasks were NOT run' "$tmp/failtasks.out" \
    && [[ ! -e "$kit/never-ran" ]] \
    || fail "task failure/hard-stop summary wrong: rc=$rc $(cat "$tmp/failtasks.out")"
ok "failure injection: network, apt bulk fallback, exit-1 vs exit-2 hard stop"

# ── 5. DNS fallback is absolute (no unbound variable) ─────────
dns_state="$tmp/dns-state"
if ! env -u DNS_SERVER bash -c '
    source "$DORIS_DIR/lib.sh"
    DORIS_STATE="$1"
    mkdir -p "$DORIS_STATE"
    [[ "$DEFAULT_ROUTER_DNS" == "192.168.1.1" ]] || exit 1
    [[ "$(doris_dns_server)" == "192.168.1.1" ]] || exit 2
    echo router > "$DORIS_STATE/mode"; echo 192.168.1.7 > "$DORIS_STATE/router-ip"
    [[ "$(doris_dns_server)" == "192.168.1.7" ]] || exit 3
    echo direct > "$DORIS_STATE/mode"
    [[ -z "$(doris_dns_server)" ]] || exit 4
    echo router > "$DORIS_STATE/mode"; rm -f "$DORIS_STATE/router-ip"
    [[ "$(doris_dns_server)" == "192.168.1.1" ]] || exit 5
' _ "$dns_state" 2>"$tmp/dns.out"; then
    fail "DNS default/router/direct fallback failed: $(cat "$tmp/dns.out")"
fi
dns_state="$tmp/dns-state-custom"
if ! env DNS_SERVER=10.0.0.53 bash -c '
    source "$DORIS_DIR/lib.sh"
    DORIS_STATE="$1"
    mkdir -p "$DORIS_STATE"
    [[ "$DEFAULT_ROUTER_DNS" == "10.0.0.53" ]] || exit 1
    [[ "$(doris_dns_server)" == "10.0.0.53" ]] || exit 2
' _ "$dns_state" 2>"$tmp/dns.out"; then
    fail "DNS DNS_SERVER override failed: $(cat "$tmp/dns.out")"
fi
ok "DNS fallback absolute: default, router-ip, direct, DNS_SERVER override"

# ── 6. task 13 wires the weekly lockd cron block idempotently ─
cron_home="$tmp/cron-home"
fakebin="$tmp/fakebin"
mkdir -p "$cron_home/bin" "$cron_home/.config/Thunar" "$cron_home/.config/openbox" "$fakebin"
cat > "$cron_home/bin/lockd" <<'EOF'
#!/usr/bin/env bash
[[ -n "${LOCKD_CALL_LOG:-}" ]] && printf '%s\n' "${1:-}" >> "$LOCKD_CALL_LOG"
case "${1:-}" in
  --selftest) exit 0 ;;
  --update-age) echo "managed age is already up to date (fixture)"; exit 0 ;;
  --print-age) echo "managed 1.4.0 /fake/lockd/age"; exit 0 ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$cron_home/bin/lockd"
mkdir -p "$cron_home/.local/share/lockd/age/current/bin"
printf '#!/bin/sh\necho age 1.4.0\n' > "$cron_home/.local/share/lockd/age/current/bin/age"
chmod +x "$cron_home/.local/share/lockd/age/current/bin/age"
cat > "$fakebin/crontab" <<'EOF'
#!/bin/sh
f="${CRONTAB_FILE:?}"
case "${1:-}" in
  -l) if [ -f "$f" ]; then cat "$f"; else exit 1; fi ;;
  -) cat > "$f" ;;
  *) exit 2 ;;
esac
EOF
cat > "$fakebin/update-mime-database" <<'STUB'
#!/bin/sh
mkdir -p "$1"
: > "$1/mime.cache"
printf 'called\n' >> "${MIME_CALLS:?}"
STUB
printf '#!/bin/sh\nexit 0\n' > "$fakebin/xmllint"
chmod +x "$fakebin/crontab" "$fakebin/update-mime-database" "$fakebin/xmllint"
cat > "$cron_home/.config/Thunar/uca.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<actions>
  <action>
    <name>Existing action</name>
  </action>
</actions>
EOF
cat > "$cron_home/.config/openbox/rc.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config>
  <keyboard>
    <keybind key="C-A-e">
      <action name="Execute"><execute>true</execute></action>
    </keybind>
  </keyboard>
</openbox_config>
EOF
cronfile="$tmp/crontab.txt"
cat > "$cronfile" <<'EOF'
MAILTO=""
0 3 * * * /usr/local/bin/backup --quiet
EOF
mime_calls="$tmp/mime-calls"
lockd_calls="$tmp/lockd-calls"
run_task13() {
    env DORIS_TEST_HOME="$cron_home" DORIS_TEST_CRONTAB="$fakebin/crontab" \
        PATH="$fakebin:$PATH" CRONTAB_FILE="$cronfile" MIME_CALLS="$mime_calls" \
        LOCKD_CALL_LOG="$lockd_calls" \
        bash "$kit/tasks/user/13-lockd.sh" >"$1" 2>&1
}
run_task13 "$tmp/task13-a.out" || fail "task 13 first run failed: $(cat "$tmp/task13-a.out")"
grep -qF 'MAILTO=""' "$cronfile" \
    && grep -qF '0 3 * * * /usr/local/bin/backup --quiet' "$cronfile" \
    && grep -q 'managed age ready: managed 1.4.0' "$tmp/task13-a.out" \
    && grep -q '^--selftest$' "$lockd_calls" \
    && grep -q '^--update-age$' "$lockd_calls" \
    && [[ "$(grep -cF '# >>> lockd update checks >>>' "$cronfile")" -eq 1 ]] \
    && [[ "$(grep -cF '# <<< lockd update checks <<<' "$cronfile")" -eq 1 ]] \
    && grep -qE '^0 9 \* \* 1 .*LOCKD_SCHEDULED=1.*DISPLAY=:0.*bin/lockd --check-age$' "$cronfile" \
    && grep -qE '^0 9 \* \* 4 .*LOCKD_SCHEDULED=1.*DISPLAY=:0.*bin/lockd --check-age$' "$cronfile" \
    && [[ "$(grep -c -- '--check-age' "$cronfile")" -eq 2 ]] \
    || fail "task 13 cron block wrong: $(cat "$cronfile")"
cron_before=$(cat "$cronfile")
lockd_calls_before=$(wc -l < "$lockd_calls")
run_task13 "$tmp/task13-b.out" || fail "task 13 second run failed: $(cat "$tmp/task13-b.out")"
[[ "$(cat "$cronfile")" == "$cron_before" ]] \
    || fail "task 13 changed the crontab on re-run: $(cat "$cronfile")"
[[ "$(wc -l < "$lockd_calls")" -eq "$lockd_calls_before" ]] \
    || fail "task 13 re-ran lockd selftest/update-age on rerun: $(cat "$lockd_calls")"
grep -q 'lockd already verified and wired for this script - no action' "$tmp/task13-b.out" \
    || fail "task 13 did not short-circuit on verified rerun: $(cat "$tmp/task13-b.out")"
[[ -f "$cron_home/.local/share/mime/mime.cache" && "$(wc -l < "$mime_calls")" -eq 1 ]] \
    || fail "task 13 did not regenerate mime cache exactly once on first run"
ok "task 13 lockd cron block: preserves user lines, one marker block, idempotent"

# Thunar actions: first run wires the three lockd actions; reruns must not
# rewrite uca.xml or its .bak-lockd sibling, even after the stamp is absent
# (legacy pre-stamp installs record state without re-running lockd).
uca="$cron_home/.config/Thunar/uca.xml"
[[ "$(grep -cF '<name>lockd:' "$uca")" -eq 3 ]] \
    || fail "task 13 did not add three lockd Thunar actions"
[[ -f "$cron_home/.config/doris/lockd-verified" ]] || fail "task 13 did not write lockd-verified stamp"
uca_before="$(cat "$uca")"
uca_bak_before="$(cat "$uca.bak-lockd")"
uca_mtime_before="$(stat -c %Y "$uca")"
uca_bak_mtime_before="$(stat -c %Y "$uca.bak-lockd")"
sleep 1
rm -f "$cron_home/.config/doris/lockd-verified"
run_task13 "$tmp/task13-c.out" || fail "task 13 third run failed: $(cat "$tmp/task13-c.out")"
[[ "$(cat "$uca")" == "$uca_before" ]] || fail "task 13 rewrote uca.xml on rerun"
[[ "$(cat "$uca.bak-lockd")" == "$uca_bak_before" ]] || fail "task 13 rewrote uca.xml.bak-lockd on rerun"
[[ "$(stat -c %Y "$uca")" == "$uca_mtime_before" ]] || fail "task 13 touched uca.xml mtime on rerun"
[[ "$(stat -c %Y "$uca.bak-lockd")" == "$uca_bak_mtime_before" ]] || fail "task 13 touched uca.xml.bak-lockd mtime on rerun"
grep -q 'lockd wiring already present - recorded verified state, no action' "$tmp/task13-c.out" \
    || fail "task 13 did not short-circuit legacy wired install: $(cat "$tmp/task13-c.out")"
[[ "$(wc -l < "$mime_calls")" -eq 1 ]] \
    || fail "task 13 regenerated mime cache on rerun"
[[ -f "$cron_home/.config/doris/lockd-verified" ]] || fail "task 13 did not restore stamp on legacy rerun"
[[ "$(wc -l < "$lockd_calls")" -eq "$lockd_calls_before" ]] \
    || fail "task 13 called lockd during legacy no-action rerun"
ok "task 13 Thunar actions + mime cache: wired once, then left alone without churn"

# ── 7. doc generation from announce lines ───────────────────
if ! env DORIS_TEST_HOME="$home" bash "$kit/tools/gendoc.sh" "$tmp/what-it-is.md" \
    >"$tmp/gendoc.out" 2>&1; then
    fail "gendoc failed: $(cat "$tmp/gendoc.out")"
fi
[[ -s "$tmp/what-it-is.md" ]] \
    && grep -q '^# what it is' "$tmp/what-it-is.md" \
    && grep -q '^\*\*THE LOCK\*\*' "$tmp/what-it-is.md" \
    && grep -qi 'legacy-key warnings' "$tmp/what-it-is.md" \
    || fail "gendoc output missing expected task narration"
ok "gendoc builds what-it-is.md from task announce lines"

echo "runtime selftest: PASS"
