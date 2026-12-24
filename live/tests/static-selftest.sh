#!/usr/bin/env bash
# 2026 machiner opencode
# Proves the static gate itself: passes the good fixture and rejects bad ones.
set -euo pipefail

LIVE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
OUT="$WORK/static.out"

mkfixture() {
    local dest="$1"
    mkdir -p "$dest/config"
    cp -a "$LIVE_DIR/build.sh" "$LIVE_DIR/.gitignore" "$dest/"
    cp -a "$LIVE_DIR/config/bootloaders" "$LIVE_DIR/config/hooks" \
          "$LIVE_DIR/config/package-lists" "$LIVE_DIR/config/archives" \
          "$LIVE_DIR/config/network" "$dest/config/"
    cp -a "$LIVE_DIR/tests" "$dest/"
    mkdir -p "$dest/../home" "$dest/../config/openbox" \
             "$dest/../config/lxpanel/default/panels" "$dest/../bin" \
             "$dest/../tools" "$dest/../local/share/icons/kora" \
             "$dest/../local/share/themes/Gruvbox-Dark" \
             "$dest/../local/share/fonts/Hack" "$dest/../Pictures/backgrounds" \
             "$dest/../hardening/nftables" "$dest/../hardening/modules-load.d" \
             "$dest/../hardening/sysctl.d" "$dest/../hardening/journald" \
             "$dest/../hardening/systemd" "$dest/../hardening/cron.d" \
             "$dest/../hardening/loginfetch" "$dest/../packages"
    printf 'if [ "$(tty)" = "/dev/tty1" ]; then startx; fi\n' > "$dest/../home/.profile"
    printf '#!/bin/sh\n' > "$dest/../home/.xinitrc"
    printf '# bashrc\n' > "$dest/../home/.bashrc"
    printf '<openbox_config/>\n' > "$dest/../config/openbox/rc.xml"
    printf '#!/bin/sh\n' > "$dest/../config/openbox/autostart"
    printf '<openbox_menu/>\n' > "$dest/../config/openbox/menu.xml"
    printf '[panel]\n' > "$dest/../config/lxpanel/default/panels/panel"
    printf '[DESKTOP_0] feh --bg-fill /home/$USER/Pictures/backgrounds/venus.jpg\n' > "$dest/../config/wallpapers.cfg"
    for tool in doris-welcome waldesk doris-theme; do
        printf '#!/bin/sh\n' > "$dest/../bin/$tool"
        chmod +x "$dest/../bin/$tool"
    done
    printf '#!/bin/sh\n# DORIS_LIVE\n# TIMEZONE\n# timedatectl set-timezone\n' > "$dest/../tools/mkwelcome.sh"
    printf '#!/bin/sh\n# DORIS_LIVE\n' > "$dest/../tools/gendoc.sh"
    printf 'dbus\ndbus-x11\ndbus-user-session\nsystemd-timesyncd\ncron\n' > "$dest/../packages/core.list"
    printf 'icon\n' > "$dest/../local/share/icons/kora/x"
    printf 'theme\n' > "$dest/../local/share/themes/Gruvbox-Dark/x"
    printf 'font\n' > "$dest/../local/share/fonts/Hack/x"
    printf 'wallpaper\n' > "$dest/../Pictures/backgrounds/venus.jpg"
    printf '#!/usr/sbin/nft -f\n' > "$dest/../hardening/nftables/nftables.conf"
    printf 'nf_conntrack_ftp\n' > "$dest/../hardening/modules-load.d/ftp-helper.conf"
    printf 'kernel.kptr_restrict = 2\n' > "$dest/../hardening/sysctl.d/60-doris-privacy.conf"
    printf '[Journal]\nSystemMaxUse=64M\n' > "$dest/../hardening/journald/journald.conf"
    printf '[Unit]\n' > "$dest/../hardening/systemd/cpufreq-governor.service"
    printf '22 4 * * 1 root true\n' > "$dest/../hardening/cron.d/debsecan"
    printf '#!/bin/sh\n' > "$dest/../hardening/loginfetch/loginfetch"
    printf '[Service]\n' > "$dest/../hardening/loginfetch/getty-override.conf"
}

run_static() {
    local dir="$1"
    DORIS_LIVE_DIR="$dir" bash "$dir/tests/static.sh" >"$OUT" 2>&1
}

expect_pass() {
    local dir="$1" label="$2"
    if run_static "$dir"; then
        echo "  ok: $label"
    else
        echo "  HARD: $label failed:" >&2
        cat "$OUT" >&2
        exit 1
    fi
}

expect_reject() {
    local dir="$1" label="$2"
    if run_static "$dir"; then
        echo "  HARD: $label fixture was not rejected" >&2
        exit 1
    fi
    echo "  ok: $label fixture rejected"
}

mkfixture "$WORK/good"
expect_pass "$WORK/good" "good fixture passes"

mkfixture "$WORK/bad-timeout"
sed -i 's/^set timeout=10$/set timeout=3/' "$WORK/bad-timeout/config/bootloaders/grub-pc/grub.cfg"
expect_reject "$WORK/bad-timeout" "wrong timeout"

mkfixture "$WORK/bad-pkg"
sed -i '/^sudo$/d' "$WORK/bad-pkg/config/package-lists/doris-live.list.chroot"
expect_reject "$WORK/bad-pkg" "missing package"

mkfixture "$WORK/bad-syntax"
printf '\nif then fi\n' >> "$WORK/bad-syntax/build.sh"
expect_reject "$WORK/bad-syntax" "broken syntax"

# Builder flags must be checked for real (not just grep for "--").
for case_spec in \
    "missing-debian-installer|/--debian-installer none/d" \
    "missing-memtest|/--memtest none/d" \
    "wrong-username|s/username=doris/username=someone/" \
    "missing-autologin|s/ autologin//"; do
    name="${case_spec%%|*}"
    sed_expr="${case_spec#*|}"
    mkfixture "$WORK/bad-$name"
    sed -i "$sed_expr" "$WORK/bad-$name/build.sh"
    expect_reject "$WORK/bad-$name" "$name"
done

# Hostname is DORiS branding (username remains lowercase doris).
mkfixture "$WORK/bad-hostname"
sed -i 's/hostname=DORiS/hostname=doris/' "$WORK/bad-hostname/build.sh"
expect_reject "$WORK/bad-hostname" "lowercase hostname"

# GRUB boot entry must carry the DORiS label, not live-build's generic label.
mkfixture "$WORK/bad-grub-entry"
sed -i 's/menuentry "Boot DORiS Live"/menuentry "Live system (amd64)"/' \
    "$WORK/bad-grub-entry/config/bootloaders/grub-pc/grub.cfg"
expect_reject "$WORK/bad-grub-entry" "generic GRUB entry"

# Missing authored boot assets must fail before a source build.
mkfixture "$WORK/bad-missing-grub-config"
rm "$WORK/bad-missing-grub-config/config/bootloaders/grub-pc/config.cfg"
expect_reject "$WORK/bad-missing-grub-config" "missing GRUB config.cfg"

mkfixture "$WORK/bad-missing-stdmenu"
rm "$WORK/bad-missing-stdmenu/config/bootloaders/isolinux/stdmenu.cfg"
expect_reject "$WORK/bad-missing-stdmenu" "missing isolinux stdmenu.cfg"

# The iso-hybrid build uses isolinux; a duplicate syslinux bootloader dir is redundant.
mkfixture "$WORK/bad-redundant-syslinux"
mkdir -p "$WORK/bad-redundant-syslinux/config/bootloaders/syslinux"
cp "$WORK/bad-redundant-syslinux/config/bootloaders/isolinux/splash.png" \
   "$WORK/bad-redundant-syslinux/config/bootloaders/syslinux/splash.png"
expect_reject "$WORK/bad-redundant-syslinux" "redundant syslinux bootloader dir"

mkfixture "$WORK/bad-missing-clean-hook"
rm "$WORK/bad-missing-clean-hook/config/hooks/live/0200-clean-isolinux.hook.binary"
expect_reject "$WORK/bad-missing-clean-hook" "missing isolinux cleanup hook"

mkfixture "$WORK/bad-missing-archive"
rm "$WORK/bad-missing-archive/config/archives/mozilla.list.chroot"
expect_reject "$WORK/bad-missing-archive" "missing external repo archive"

# Ticket 04 static desktop/asset checks must fail fast.
mkfixture "$WORK/bad-overlay"
sed -i '/cp -a "\$REPO_DIR\/home\/\."/d' "$WORK/bad-overlay/build.sh"
expect_reject "$WORK/bad-overlay" "overlay missing home copy"

mkfixture "$WORK/bad-missing-desktop-asset"
rm "$WORK/bad-missing-desktop-asset/../config/openbox/autostart"
expect_reject "$WORK/bad-missing-desktop-asset" "missing desktop autostart asset"

mkfixture "$WORK/bad-missing-hardening"
rm "$WORK/bad-missing-hardening/../hardening/nftables/nftables.conf"
expect_reject "$WORK/bad-missing-hardening" "missing hardening nftables asset"

mkfixture "$WORK/bad-missing-live-dns-config"
rm "$WORK/bad-missing-live-dns-config/config/network/00-doris-live-dns.conf"
expect_reject "$WORK/bad-missing-live-dns-config" "missing live DNS config"

mkfixture "$WORK/bad-missing-alternatives-hook"
sed -i '/x-file-manager/d' "$WORK/bad-missing-alternatives-hook/config/hooks/live/0300-live-hardening.chroot"
expect_reject "$WORK/bad-missing-alternatives-hook" "missing live alternatives hook"

mkfixture "$WORK/bad-core-missing-dbus-user-session"
sed -i '/^dbus-user-session$/d' "$WORK/bad-core-missing-dbus-user-session/../packages/core.list"
expect_reject "$WORK/bad-core-missing-dbus-user-session" "missing dbus-user-session in core.list"

mkfixture "$WORK/bad-core-extraneous-volume-pkgs"
printf 'thunar-volman\ngvfs-fuse\n' >> "$WORK/bad-core-extraneous-volume-pkgs/../packages/core.list"
expect_reject "$WORK/bad-core-extraneous-volume-pkgs" "extraneous thunar-volman/gvfs-fuse in core.list"

# A failed duplicate-package check must not still print a success line.
mkfixture "$WORK/bad-dup-pkg"
echo 'live-boot' >> "$WORK/bad-dup-pkg/config/package-lists/doris-live.list.chroot"
if run_static "$WORK/bad-dup-pkg"; then
    echo "  HARD: duplicate package fixture was not rejected" >&2
    exit 1
elif grep -q 'ok: no duplicate base live packages' "$OUT"; then
    echo "  HARD: duplicate package failure still printed success line" >&2
    exit 1
else
    echo "  ok: duplicate package fixture rejected without false success"
fi

echo "static gate selftest OK"
