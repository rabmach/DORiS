#!/usr/bin/env bash
# 2026 machiner opencode
# Static live-disc gates: cheap checks only, no QEMU and no network.
set -euo pipefail

LIVE_DIR="${DORIS_LIVE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$LIVE_DIR"

fail=0
ok()   { printf '  ok: %s\n' "$*"; }
hard() { printf '  HARD: %s\n' "$*" >&2; fail=$((fail + 1)); }

mapfile -t CONTRACT < <(python3 - <<'PY'
import sys
sys.path.insert(0, "tests")
import proof_contract as c
for value in (c.BLURB, c.FORBIDDEN_MENU, c.BOOT_ENTRY_LABEL, c.GRUB_TIMEOUT, c.SYSLINUX_TIMEOUT):
    print(value)
PY
)
if (( ${#CONTRACT[@]} != 5 )); then
    printf '  HARD: proof_contract.py unreadable\n' >&2
    exit 1
fi
BLURB="${CONTRACT[0]}"
FORBIDDEN="${CONTRACT[1]}"
ENTRY_LABEL="${CONTRACT[2]}"
GRUB_TIMEOUT="${CONTRACT[3]}"
SYS_TIMEOUT="${CONTRACT[4]}"

has() { grep -qE -- "$2" "$1" 2>/dev/null; }
assert_has() {
    local file="$1" pattern="$2" label="$3"
    if [[ -f "$file" ]] && has "$file" "$pattern"; then ok "$label"; else hard "$label"; fi
}
assert_no() {
    local file="$1" pattern="$2" label="$3"
    if [[ -f "$file" ]] && ! has "$file" "$pattern"; then ok "$label"; else hard "$label"; fi
}
assert_menu_clean() {
    local file="$1" label="$2"
    if [[ -f "$file" ]] && ! grep -qiE -- "$FORBIDDEN" "$file"; then
        ok "$label"
    else
        hard "$label"
    fi
}

# ---- builder + authored inputs -------------------------------------------
[[ -x build.sh ]] || hard "build.sh missing or not executable"
bash -n build.sh && ok "build.sh syntax" || hard "build.sh syntax error"
assert_has build.sh '--debian-installer[[:space:]]+none' "debian-installer disabled in builder flags"
assert_has build.sh '--memtest[[:space:]]+none' "memtest disabled in builder flags"
assert_has build.sh '--bootloaders[[:space:]]+"?syslinux grub-efi"?' "BIOS+UEFI bootloaders selected"
assert_has build.sh 'username=doris' "live identity username=doris"
assert_has build.sh 'hostname=DORiS' "live hostname=DORiS"
assert_has build.sh '(^|[[:space:]])autologin([[:space:]]|")' "live autologin enabled"
assert_no build.sh 'persistence' "RAM-only boot options (no persistence)"
assert_no build.sh '--cache-stages[[:space:]]+none' "no invalid live-build cache stage value"
assert_has build.sh 'nox11autologin' "live-config xinit hook disabled for DORiS profile startx"
assert_has ../home/.profile '/dev/tty1' "DORiS profile starts X on tty1"
assert_has ../home/.profile 'startx' "DORiS profile starts X via startx"
assert_has build.sh 'packages/core\.list' "builder derives live core packages from core.list"
assert_no build.sh 'extras\.list' "builder excludes optional extras"
for pkg in intel-microcode amd64-microcode intel-media-va-driver-non-free i965-va-driver; do
    assert_has build.sh "$pkg" "builder includes vendor package $pkg"
done

for pat in 'config/common' 'config/package-lists/live.list.chroot' 'config/hooks/live/*.hook.chroot' 'output/'; do
    if grep -qxF -- "$pat" .gitignore 2>/dev/null; then
        ok ".gitignore covers generated $pat"
    else
        hard ".gitignore missing generated pattern: $pat"
    fi
done

# ---- GRUB: one entry, 10s, exact blurb, no installer/memtest/failsafe -----
G=config/bootloaders/grub-pc/grub.cfg
assert_has "$G" "^set timeout=${GRUB_TIMEOUT}$" "GRUB timeout=${GRUB_TIMEOUT}"
assert_has "$G" '^set default=0$' "GRUB default entry=0"
assert_has "$G" "menuentry \"${ENTRY_LABEL}\"" "GRUB DORiS entry label"
assert_no "$G" 'menuentry[[:space:]]+"Live system' "GRUB generic entry absent"
assert_menu_clean "$G" "GRUB has no install/memtest/failsafe/utilities menu"
assert_has config/bootloaders/grub-pc/config.cfg 'source /boot/grub/theme.cfg' "GRUB config loads DORiS theme"
assert_has config/bootloaders/grub-pc/live-theme/theme.txt \
    "$BLURB" "GRUB exact welcome blurb"
assert_no config/bootloaders/grub-pc/live-theme/theme.txt 'icon_heigh[[:space:]]' "GRUB theme icon_height spelling"
if [[ -e config/bootloaders/syslinux ]]; then
    hard "redundant syslinux bootloader dir (iso-hybrid uses isolinux)"
else
    ok "no redundant syslinux bootloader dir"
fi
for f in \
    config/bootloaders/grub-pc/grub.cfg \
    config/bootloaders/grub-pc/config.cfg \
    config/bootloaders/grub-pc/live-theme/theme.txt \
    config/bootloaders/grub-pc/live-theme/background.png \
    config/bootloaders/grub-pc/splash.png \
    config/bootloaders/isolinux/isolinux.cfg \
    config/bootloaders/isolinux/live.cfg.in \
    config/bootloaders/isolinux/stdmenu.cfg \
    config/bootloaders/isolinux/splash.png \
    config/package-lists/doris-live.list.chroot \
    config/hooks/live/0100-live-user.chroot \
    config/hooks/live/0200-clean-isolinux.hook.binary \
    config/archives/mozilla.list.chroot \
    config/archives/mozilla.pref.chroot \
    config/archives/mozilla.key.chroot \
    config/archives/helium.list.chroot \
    config/archives/helium.key.chroot \
    config/archives/sublime-text.list.chroot \
    config/archives/sublime-text.key.chroot; do
    [[ -s "$f" ]] && ok "authored $f" || hard "missing authored $f"
done

# ---- ticket 04 desktop assets + overlay ----------------------------------
for f in \
    ../home/.profile \
    ../home/.xinitrc \
    ../home/.bashrc \
    ../config/openbox/rc.xml \
    ../config/openbox/autostart \
    ../config/openbox/menu.xml \
    ../config/lxpanel/default/panels/panel \
    ../config/wallpapers.cfg \
    ../bin/doris-welcome \
    ../bin/waldesk \
    ../bin/doris-theme \
    ../tools/mkwelcome.sh \
    ../tools/gendoc.sh \
    ../Pictures/backgrounds/venus.jpg; do
    [[ -s "$f" ]] && ok "desktop asset $f" || hard "missing desktop asset $f"
done
for d in ../local/share/icons/kora ../local/share/themes/Gruvbox-Dark ../local/share/fonts/Hack; do
    [[ -d "$d" ]] && ok "desktop asset dir $d" || hard "missing desktop asset dir $d"
done
assert_has build.sh 'cp -a "\$REPO_DIR/home/\."' "overlay copies home dotfiles"
assert_has build.sh 'cp -a "\$REPO_DIR/config/\."' "overlay copies DORiS configs"
assert_has build.sh 'cp -a "\$REPO_DIR/bin/\."' "overlay copies ~/bin"
assert_has build.sh 'cp -a "\$REPO_DIR/local/share/scripts/\."' "overlay copies local scripts"
assert_has build.sh 'cp -a "\$REPO_DIR/Pictures/\."' "overlay copies wallpapers"
assert_has build.sh 'for asset in icons themes fonts' "overlay copies system icons/themes/fonts"
assert_has build.sh '\\\$USER' "overlay bakes USER token"
assert_has build.sh '\\\$HOSTNAME' "overlay bakes HOSTNAME token"
assert_has build.sh "name '\*\.bak-\*' -delete" "overlay excludes backup files"
assert_has build.sh 'chmod \+x "\$overlay/home/doris/\.xinitrc"' "overlay makes .xinitrc executable"
assert_has build.sh 'chmod \+x .*\.config/openbox/autostart' "overlay makes autostart executable"
assert_has build.sh 'mkwelcome\.sh' "overlay generates welcome.txt"
assert_has build.sh 'gendoc\.sh' "overlay generates what-it-is.md"
assert_has build.sh 'DORIS_LIVE=true' "overlay generates live-context welcome/doc"
assert_no build.sh 'lines\[2\]' "overlay does not post-process generated doc text"
assert_has build.sh 'session\.conf' "overlay excludes developer Geany session state"
for f in \
    ../hardening/nftables/nftables.conf \
    ../hardening/modules-load.d/ftp-helper.conf \
    ../hardening/journald/journald.conf \
    ../hardening/systemd/cpufreq-governor.service \
    ../hardening/cron.d/debsecan \
    ../hardening/loginfetch/loginfetch \
    ../hardening/loginfetch/getty-override.conf; do
    [[ -s "$f" ]] && ok "hardening asset $f" || hard "missing hardening asset $f"
done
assert_has build.sh 'hardening/nftables/nftables\.conf' "overlay installs nftables.conf"
assert_has build.sh 'hardening/journald/journald\.conf' "overlay installs journald cap"
assert_has build.sh 'hardening/loginfetch/loginfetch' "overlay installs loginfetch"
assert_has build.sh 'hardening/loginfetch/getty-override\.conf' "overlay installs getty loginfetch override"
[[ -s config/network/00-doris-live-dns.conf ]] && ok "live DNS config authored" || hard "missing live DNS config"
assert_has config/network/00-doris-live-dns.conf '^dns=default$' "live DNS config dns=default"
assert_has config/network/00-doris-live-dns.conf '^rc-manager=file$' "live DNS config rc-manager=file"
assert_has build.sh 'config/network/00-doris-live-dns\.conf' "overlay installs live DNS config"
[[ -x config/network/90-doris-live-dns-fallback ]] && ok "live DNS fallback script authored/executable" || hard "missing/inexecutable live DNS fallback"
assert_has build.sh '90-doris-live-dns-fallback' "overlay installs DNS fallback dispatcher"
assert_has config/hooks/live/0300-live-hardening.chroot 'update-alternatives --install /usr/bin/x-file-manager x-file-manager /usr/bin/thunar 210' "hardening hook sets x-file-manager -> thunar"
assert_has config/hooks/live/0300-live-hardening.chroot 'update-alternatives --install /usr/bin/x-text-editor x-text-editor /opt/sublime_text/sublime_text 210' "hardening hook sets x-text-editor -> sublime_text"
for pkg in dbus-user-session systemd-timesyncd cron; do
    grep -qx "$pkg" ../packages/core.list && ok "core.list includes $pkg" || hard "core.list missing $pkg"
done
assert_has config/network/90-doris-live-dns-fallback 'nameserver 9\.9\.9\.9' "live DNS fallback uses 9.9.9.9"
assert_has config/network/90-doris-live-dns-fallback 'route show default' "live DNS fallback reads default gateway"
assert_has config/network/90-doris-live-dns-fallback 'doris-live-dns-fallback' "live DNS fallback marks its own file"
sh -n config/network/90-doris-live-dns-fallback && ok "syntax config/network/90-doris-live-dns-fallback" || hard "syntax config/network/90-doris-live-dns-fallback"
assert_has config/hooks/live/0300-live-hardening.chroot 'systemd-timesyncd\.service' "hardening hook enables systemd-timesyncd"
assert_has config/hooks/live/0300-live-hardening.chroot 'crontab -u doris' "hardening hook installs live theme cron"
assert_has config/hooks/live/0300-live-hardening.chroot 'doris-theme-flip' "hardening hook writes theme-flip crontab"
assert_has ../tools/mkwelcome.sh 'timedatectl set-timezone' "live welcome carries timezone remedy"
assert_has ../tools/mkwelcome.sh 'TIMEZONE' "live welcome warns about UTC timezone"
if grep -qxE 'thunar-volman|gvfs-fuse' ../packages/core.list; then
    hard "core.list reintroduced thunar-volman/gvfs-fuse (not the device-visibility fix)"
else
    ok "core.list excludes nonessential thunar-volman/gvfs-fuse"
fi
[[ -x config/hooks/live/0300-live-hardening.chroot ]] && ok "live hardening hook present" || hard "missing live hardening hook"
assert_has config/hooks/live/0300-live-hardening.chroot 'nftables\.service' "hardening hook enables nftables"
assert_has config/hooks/live/0300-live-hardening.chroot 'notification-daemon' "hardening hook wires notification autostart"
assert_has config/hooks/live/0300-live-hardening.chroot 'terminate:ctrl_alt_bksp' "hardening hook enables Ctrl+Alt+Backspace"
assert_has ../tools/mkwelcome.sh 'DORIS_LIVE' "welcome generator supports live mode"
assert_has ../tools/gendoc.sh 'DORIS_LIVE' "doc generator supports live mode"

# ---- syslinux/isolinux: one label, 10s (100 tenths), exact blurb ----------
I=config/bootloaders/isolinux
assert_has "$I/isolinux.cfg" "^timeout ${SYS_TIMEOUT}$" "syslinux timeout=${SYS_TIMEOUT} (10s)"
assert_has "$I/isolinux.cfg" "$BLURB" "syslinux exact welcome blurb"
assert_has "$I/live.cfg.in" "menu label \^${ENTRY_LABEL}" "syslinux DORiS entry label"
assert_has "$I/stdmenu.cfg" 'menu background splash.png' "syslinux splash configured"
labels=$(grep -c '^label ' "$I/live.cfg.in" 2>/dev/null || true)
if (( labels == 1 )); then ok "syslinux single boot entry"; else hard "syslinux has $labels boot entries (want 1)"; fi
assert_menu_clean "$I/isolinux.cfg" "syslinux has no install/memtest/failsafe/utilities menu"
assert_menu_clean "$I/live.cfg.in" "syslinux boot entry has no extra modes"

# ---- package ownership + live identity hook -------------------------------
P=config/package-lists/doris-live.list.chroot
missing_pkgs=0
for pkg in live-tools user-setup sudo bash dbus locales ca-certificates; do
    if ! grep -qx "$pkg" "$P" 2>/dev/null; then
        hard "live extras package missing: $pkg"
        missing_pkgs=$((missing_pkgs + 1))
    fi
done
(( missing_pkgs == 0 )) && ok "live extras packages present"
dup_pkgs=0
for pkg in live-boot live-config live-config-systemd systemd-sysv; do
    if grep -qx "$pkg" "$P" 2>/dev/null; then
        hard "duplicate base live package in authored list: $pkg (comes from generated live-build list)"
        dup_pkgs=$((dup_pkgs + 1))
    fi
done
(( dup_pkgs == 0 )) && ok "no duplicate base live packages in authored list"
H=config/hooks/live/0100-live-user.chroot
if [[ -x "$H" ]] && grep -q 'doris ALL=(ALL) NOPASSWD:ALL' "$H"; then
    ok "doris passwordless sudo hook"
else
    hard "doris sudo hook missing"
fi

# ---- syntax of every authored script --------------------------------------
for f in build.sh tests/*.sh; do
    [[ -f "$f" ]] || continue
    bash -n "$f" && ok "syntax $f" || hard "syntax $f"
done
for f in config/hooks/live/*; do
    [[ -f "$f" ]] || continue
    case "$f" in *.hook.chroot|*.bak-*) continue ;; esac
    sh -n "$f" && ok "syntax $f" || hard "syntax $f"
done
for f in tests/*.py; do
    [[ -f "$f" ]] || continue
    python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$f" \
        && ok "syntax $f" || hard "syntax $f"
done

if (( fail > 0 )); then
    printf '\nstatic live checks FAILED: %d\n' "$fail" >&2
    exit 1
fi
printf '\nstatic live checks OK\n'
