#!/usr/bin/env bash
# 2026 machiner opencode
# Proves build.sh overlay/package generation and archive collision handling
# with stubbed live-build commands (no network, no QEMU).
set -euo pipefail

LIVE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'sudo -n rm -rf "$WORK" 2>/dev/null || true' EXIT
FIX="$WORK/live"
BIN="$WORK/bin"
mkdir -p "$FIX/config" "$BIN" "$FIX/output"

cp -a "$LIVE_DIR/build.sh" "$LIVE_DIR/.gitignore" "$FIX/"
cp -a "$LIVE_DIR/config/bootloaders" "$LIVE_DIR/config/hooks" \
      "$LIVE_DIR/config/package-lists" "$LIVE_DIR/config/archives" \
      "$LIVE_DIR/config/network" "$FIX/config/"

# Minimal repo assets next to the live/ dir for overlay + package-list generation.
mkdir -p "$WORK/packages" "$WORK/home" "$WORK/config" "$WORK/bin" \
         "$WORK/local/share/scripts" "$WORK/local/share/icons/i" \
         "$WORK/local/share/themes/t" "$WORK/local/share/fonts/f" \
         "$WORK/Pictures/backgrounds" "$WORK/tools" \
         "$WORK/hardening/nftables" "$WORK/hardening/modules-load.d" \
         "$WORK/hardening/sysctl.d" "$WORK/hardening/journald" \
         "$WORK/hardening/systemd" "$WORK/hardening/cron.d" \
         "$WORK/hardening/loginfetch"
printf '# comment\nalpha\nbeta\n' > "$WORK/packages/core.list"
printf 'export WHO=$USER\n' > "$WORK/home/.bashrc"
printf 'host=$HOSTNAME\n' > "$WORK/config/app.conf"
printf '#!/bin/sh\necho ok\n' > "$WORK/bin/tool"
printf 'script\n' > "$WORK/local/share/scripts/run"
printf 'pic\n' > "$WORK/Pictures/backgrounds/wp.jpg"
printf 'icon\n' > "$WORK/local/share/icons/i/x"
printf 'theme\n' > "$WORK/local/share/themes/t/x"
printf 'font\n' > "$WORK/local/share/fonts/f/x"
mkdir -p "$WORK/config/openbox" "$WORK/config/geany"
printf 'recent_projects=/home/$USER/madcarters/madcarters.geany\nrecent_files=/home/$USER/browsah/firefox/user.js;/home/$USER/.opencode/node_modules/ini/lib/ini.js\n' > "$WORK/config/geany/session.conf"
printf '#!/bin/sh\n' > "$WORK/home/.xinitrc"
printf '#!/bin/sh\n' > "$WORK/config/openbox/autostart"
cat > "$WORK/tools/mkwelcome.sh" <<'EOF'
#!/bin/sh
if [ "${DORIS_LIVE:-}" = true ]; then
    echo "welcome back to your DORiS desktop."
    echo "LIVE TRY-IT SESSION - RAM-only, nothing here persists after reboot."
    echo "Later, bitches!"
else
    echo "welcome back to your DORiS desktop."
    echo "DNS: pinned to your trusted router (192.168.1.1)."
    echo "nftables firewall: default-DENY in and out."
fi
EOF
cat > "$WORK/tools/gendoc.sh" <<'EOF'
#!/bin/sh
if [ "${DORIS_LIVE:-}" = true ] && [ "${DORIS_LIVE_HOSTNAME:-}" = DORiS ]; then
    cat > "$1" <<'DOC'
# what it is

*for doris at DORiS - Dec 23 2026 · live try-it session (RAM-only) · DORiS v2.2*
DOC
else
    cat > "$1" <<'DOC'
# what it is

*for doris at doris - Dec 23 2026 · machine knows the router (DNS mode: router) · DORiS v2.2*
DOC
fi
EOF
printf '#!/usr/sbin/nft -f\n# nft\n' > "$WORK/hardening/nftables/nftables.conf"
printf 'nf_conntrack_ftp\n' > "$WORK/hardening/modules-load.d/ftp-helper.conf"
printf 'kernel.kptr_restrict = 2\n' > "$WORK/hardening/sysctl.d/60-doris-privacy.conf"
printf '[Journal]\nSystemMaxUse=64M\n' > "$WORK/hardening/journald/journald.conf"
printf '[Unit]\nDescription=governor\n' > "$WORK/hardening/systemd/cpufreq-governor.service"
printf '22 4 * * 1 root true\n' > "$WORK/hardening/cron.d/debsecan"
printf '#!/bin/sh\necho issue\n' > "$WORK/hardening/loginfetch/loginfetch"
printf '[Service]\nExecStartPre=-/usr/bin/loginfetch\n' > "$WORK/hardening/loginfetch/getty-override.conf"
printf 'backup\n' > "$WORK/config/app.conf.bak-opencode"
chmod +x "$WORK/bin/tool" "$WORK/tools/mkwelcome.sh" "$WORK/tools/gendoc.sh"

cat > "$BIN/dpkg" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$BIN/lb" <<'EOF'
#!/bin/sh
if [ "${1:-}" = "binary" ]; then
    printf 'built-iso\n' > live-image-amd64.hybrid.iso
fi
exit 0
EOF
cat > "$BIN/chroot" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$BIN/ip" <<'EOF'
#!/bin/sh
if [ -n "${FAKE_IP_GATEWAY:-}" ]; then
    printf 'default via %s dev eth0\n' "$FAKE_IP_GATEWAY"
fi
EOF
cat > "$BIN/date" <<'EOF'
#!/bin/sh
case "${1:-}" in
    +%Y%m%d) echo 20261223 ;;
    +%H%M%S) echo 120000 ;;
    *) exec /bin/date "$@" ;;
esac
EOF
chmod +x "$BIN/dpkg" "$BIN/lb" "$BIN/date" "$BIN/chroot" "$BIN/ip"

echo 'old-one' > "$FIX/output/doris-live-trixie-20261223.iso"

run_build() {
    local n="$1"
    if ! sudo -n env PATH="$BIN:$PATH" bash "$FIX/build.sh" --clean >"$WORK/build-$n.log" 2>&1; then
        echo "  HARD: build.sh failed in fixture:" >&2
        cat "$WORK/build-$n.log" >&2
        exit 1
    fi
}

run_build 1
run_build 2

if ! sudo -n env PATH="$BIN:$PATH" bash "$FIX/build.sh" --clean --name MyLive >"$WORK/build-named.log" 2>&1; then
    echo "  HARD: build.sh --name failed:" >&2
    cat "$WORK/build-named.log" >&2
    exit 1
fi
[[ -f "$FIX/output/MyLive.iso" ]] || { echo "  HARD: --name did not produce MyLive.iso" >&2; exit 1; }
echo "  ok: build.sh --name writes named output"

found_old=0
found_new=0
for f in "$FIX"/output/archive/*.iso; do
    [[ -f "$f" ]] || continue
    grep -qx 'old-one' "$f" && found_old=1
    grep -qx 'built-iso' "$f" && found_new=1
done

if (( found_old == 1 && found_new == 1 )); then
    echo "  ok: colliding archive names preserve both prior ISOs"
else
    echo "  HARD: archive collision lost a prior ISO (old=$found_old new=$found_new)" >&2
    ls -l "$FIX/output/archive" >&2 || true
    exit 1
fi

core="$FIX/config/package-lists/doris-core.list.chroot"
for pkg in alpha beta intel-microcode amd64-microcode intel-media-va-driver-non-free i965-va-driver; do
    grep -qx "$pkg" "$core" || { echo "  HARD: generated core list missing $pkg" >&2; exit 1; }
done
echo "  ok: core package list generated from core.list + vendor packages"

overlay="$FIX/config/includes.chroot/home/doris"
if grep -rq '\$USER\|\$HOSTNAME' "$overlay" 2>/dev/null; then
    echo "  HARD: overlay still contains unbaked identity tokens" >&2
    exit 1
fi
grep -q 'export WHO=doris' "$overlay/.bashrc"
grep -q 'host=DORiS' "$overlay/.config/app.conf"
[[ -s "$overlay/.config/doris/welcome.txt" ]]
[[ -s "$overlay/what-it-is.md" ]]
grep -q 'LIVE TRY-IT SESSION - RAM-only' "$overlay/.config/doris/welcome.txt"
if grep -qE '192\.168\.1\.1|nftables firewall|pinned to your trusted router' "$overlay/.config/doris/welcome.txt"; then
    echo "  HARD: live welcome contains host DNS or un-applied hardening claims" >&2
    exit 1
fi
grep -q '^\*for doris at DORiS - .* · live try-it session (RAM-only) · DORiS ' "$overlay/what-it-is.md"
if grep -qE 'DNS mode: router|machine knows the router' "$overlay/what-it-is.md"; then
    echo "  HARD: live what-it-is contains host network posture" >&2
    exit 1
fi
[[ -x "$overlay/bin/tool" ]]
[[ ! -e "$overlay/.config/app.conf.bak-opencode" ]]
if [[ -e "$overlay/.config/geany/session.conf" ]] || grep -rqE 'madcarters|browsah|\.opencode/node_modules' "$overlay" 2>/dev/null; then
    echo "  HARD: overlay contains developer session/project state" >&2
    exit 1
fi
for f in etc/nftables.conf etc/modules-load.d/ftp-helper.conf \
         etc/sysctl.d/60-doris-privacy.conf etc/systemd/journald.conf \
         etc/systemd/system/cpufreq-governor.service etc/cron.d/debsecan \
         usr/bin/loginfetch etc/systemd/system/getty@.service.d/override.conf \
         etc/NetworkManager/conf.d/00-doris-live-dns.conf \
         etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback; do
    [[ -s "$FIX/config/includes.chroot/$f" ]] || {
        echo "  HARD: overlay missing live hardening file: $f" >&2
        exit 1
    }
done
if grep -rIqE 'BEGIN (OPENSSH|RSA|EC|PGP) PRIVATE KEY|api_key=|token=|secret=|/home/machiner|machiner@|doris@doris' "$FIX/config/includes.chroot/home" "$FIX/config/includes.chroot/etc" 2>/dev/null; then
    echo "  HARD: overlay contains credentials/private keys/developer paths" >&2
    exit 1
fi
dns_script="$FIX/config/includes.chroot/etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback"
run_dns_fallback() {
    local file="$1" gateway="${2:-}"
    PATH="$BIN:$PATH" DORIS_RESOLV_CONF="$file" FAKE_IP_GATEWAY="$gateway" \
        sh "$dns_script" eth0 up
}

t="$WORK/resolv.test"
: > "$t"
run_dns_fallback "$t" 192.168.1.1
[[ "$(sed -n '1p' "$t")" == "nameserver 192.168.1.1" ]] \
    || { echo "  HARD: DNS fallback did not put gateway first" >&2; exit 1; }
[[ "$(sed -n '2p' "$t")" == "nameserver 9.9.9.9" ]] \
    || { echo "  HARD: DNS fallback missing public secondary" >&2; exit 1; }
grep -qF '# doris-live-dns-fallback' "$t" \
    || { echo "  HARD: DNS fallback missing marker" >&2; exit 1; }

printf 'nameserver 1.2.3.4\n' > "$t"
run_dns_fallback "$t" 192.168.1.1
[[ "$(cat "$t")" == "nameserver 1.2.3.4" ]] \
    || { echo "  HARD: DNS fallback overwrote DHCP resolver" >&2; exit 1; }

printf 'nameserver 9.9.9.9\n# doris-live-dns-fallback\n' > "$t"
run_dns_fallback "$t" 192.168.1.1
[[ "$(sed -n '1p' "$t")" == "nameserver 192.168.1.1" ]] \
    || { echo "  HARD: DNS fallback did not upgrade stale public-only fallback" >&2; exit 1; }
[[ "$(grep -c '^nameserver 9.9.9.9$' "$t")" -eq 1 ]] \
    || { echo "  HARD: DNS fallback duplicated public fallback" >&2; exit 1; }

: > "$t"
run_dns_fallback "$t" ""
[[ "$(sed -n '1p' "$t")" == "nameserver 9.9.9.9" ]] \
    || { echo "  HARD: DNS fallback missing public-only branch" >&2; exit 1; }
grep -qF '# doris-live-dns-fallback' "$t" \
    || { echo "  HARD: public-only fallback missing marker" >&2; exit 1; }
echo "  ok: live DNS fallback prefers gateway, preserves DHCP, upgrades stale fallback, falls back to 9.9.9.9"
echo "  ok: live hardening files installed into overlay"
echo "  ok: overlay secret/developer-path scan clean"
echo "  ok: desktop overlay baked tokens, welcome, executable bits, no backups, no developer session state"
echo "build selftest OK"
