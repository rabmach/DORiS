#!/usr/bin/env bash
# 2026 machiner opencode
# DORiS live try-it disc builder (optional artifact; restore path untouched).
set -Eeuo pipefail

LIVE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$LIVE_DIR/.." && pwd)"
OUT_DIR="$LIVE_DIR/output"
DIST="trixie"
ARCH="amd64"
CORE_LIST="$REPO_DIR/packages/core.list"
VENDOR_PKGS=(intel-microcode amd64-microcode intel-media-va-driver-non-free i965-va-driver)

BUILD_DEPS=(
    live-build debootstrap xorriso squashfs-tools isolinux syslinux-common
    mtools grub-efi-amd64-bin grub-efi-ia32-bin grub-pc-bin librsvg2-bin
    appstream dctrl-tools
)

usage() {
    cat <<'EOF'
DORiS live try-it disc builder (optional artifact; restore path untouched)

Usage:
  sudo ./live/build.sh                  build the ISO from the authored live/ inputs
  sudo ./live/build.sh --clean          remove live-build work artifacts first (outputs kept)
  sudo ./live/build.sh --name NAME      name the output NAME.iso (default: date stamp)
  sudo ./live/build.sh --help

Output:
  live/output/doris-live-trixie-YYYYMMDD.iso (or live/output/NAME.iso with --name)
  Existing outputs are preserved in live/output/archive/ if a name would collide.

Build-host prerequisites (Debian trixie):
  live-build debootstrap xorriso squashfs-tools isolinux syslinux-common
  mtools grub-efi-amd64-bin grub-efi-ia32-bin grub-pc-bin librsvg2-bin
  appstream dctrl-tools

The build needs apt/network for Debian packages; the finished live disc runs offline.
EOF
    exit 0
}

CLEAN=false
NAME=""
ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
    case "$1" in
        --clean) CLEAN=true; shift ;;
        --name)
            [[ $# -ge 2 && -n "$2" ]] || { echo "live/build.sh: --name needs a non-empty value" >&2; exit 1; }
            NAME="$2"; shift 2 ;;
        --name=*)
            NAME="${1#--name=}"
            [[ -n "$NAME" ]] || { echo "live/build.sh: --name needs a non-empty value" >&2; exit 1; }
            shift ;;
        -h|--help) usage ;;
        *) echo "live/build.sh: unknown option '$1' (try --help)" >&2; exit 1 ;;
    esac
done
if [[ -n "$NAME" && "$NAME" == */* ]]; then
    echo "live/build.sh: --name must be a file name, not a path" >&2
    exit 1
fi
NAME="${NAME%.iso}"

if [[ "$(id -u)" -ne 0 ]]; then
    printf 'live/build.sh: must run as root: ' >&2
    printf '%q ' sudo "$LIVE_DIR/build.sh" "${ORIG_ARGS[@]}" >&2
    printf '\n' >&2
    exit 1
fi

MISSING=()
for dep in "${BUILD_DEPS[@]}"; do
    dpkg -s "$dep" >/dev/null 2>&1 || MISSING+=("$dep")
done
if (( ${#MISSING[@]} )); then
    echo "live/build.sh: missing build prerequisites: ${MISSING[*]}" >&2
    echo "  Install with: sudo apt-get install -y ${MISSING[*]}" >&2
    echo "  (or see live/README.md)" >&2
    exit 1
fi

for authored in \
    "$LIVE_DIR/config/bootloaders/grub-pc/grub.cfg" \
    "$LIVE_DIR/config/bootloaders/isolinux/isolinux.cfg" \
    "$LIVE_DIR/config/package-lists/doris-live.list.chroot" \
    "$LIVE_DIR/config/hooks/live/0100-live-user.chroot" \
    "$LIVE_DIR/config/hooks/live/0200-clean-isolinux.hook.binary" \
    "$LIVE_DIR/config/archives/mozilla.list.chroot" \
    "$LIVE_DIR/config/archives/helium.list.chroot" \
    "$LIVE_DIR/config/archives/sublime-text.list.chroot" \
    "$CORE_LIST"; do
    [[ -f "$authored" ]] || {
        echo "live/build.sh: missing authored live input: $authored" >&2
        exit 1
    }
done

cd "$LIVE_DIR"
mkdir -p "$OUT_DIR"

stale_umount() {
    umount -l "$LIVE_DIR/chroot/sys/firmware/efi/efivars" 2>/dev/null || true
    for mnt in chroot/sys chroot/proc chroot/dev/pts chroot/dev/shm chroot/dev chroot/run; do
        umount -l "$LIVE_DIR/$mnt" 2>/dev/null || true
    done
}

if $CLEAN; then
    echo "== cleaning live-build work artifacts (keeping outputs) =="
    stale_umount
    lb clean --purge >/dev/null 2>&1 || true
fi

# One source of truth: authored live/config files only. This command generates
# live-build's boilerplate config each run; nothing generated is committed.
# Cache stages are disabled by passing a whitespace value: live-build has no
# explicit off value, its automatic bootstrap cache copy trips over
# debootstrap's mounted sysfs, and this build uses no cached stages. The
# whitespace value avoids live-build's invalid-stage warning without copying
# any cache into the image.
lb config noauto \
    --architecture "$ARCH" \
    --distribution "$DIST" \
    --archive-areas "main contrib non-free non-free-firmware" \
    --binary-images iso-hybrid \
    --bootloaders "syslinux grub-efi" \
    --debian-installer none \
    --memtest none \
    --apt-recommends false \
    --firmware-chroot false \
    --firmware-binary false \
    --linux-flavours amd64 \
    --linux-packages linux-image \
    --initramfs live-boot \
    --initsystem systemd \
    --bootappend-live "boot=live components username=doris hostname=DORiS autologin nox11autologin quiet" \
    --bootappend-live-failsafe "none" \
    --iso-application "DORiS Live" \
    --iso-publisher "DORiS" \
    --iso-volume "DORiS trixie" \
    --checksums sha256 \
    --zsync false \
    --compression none \
    --source false \
    --cache-indices false \
    --cache-packages false \
    --cache-stages " "

generate_package_lists() {
    mkdir -p config/package-lists
    {
        grep -vE '^[[:space:]]*(#|$)' "$CORE_LIST"
        printf '%s\n' "${VENDOR_PKGS[@]}"
    } > config/package-lists/doris-core.list.chroot
}

generate_overlay() {
    local overlay="$LIVE_DIR/config/includes.chroot"
    rm -rf "$overlay"
    mkdir -p "$overlay/home/doris/.config" \
             "$overlay/home/doris/bin" \
             "$overlay/home/doris/.local/share/scripts" \
             "$overlay/home/doris/Pictures" \
             "$overlay/home/doris/Desktop" \
             "$overlay/home/doris/Documents" \
             "$overlay/home/doris/Downloads" \
             "$overlay/home/doris/Music" \
             "$overlay/home/doris/Videos"
    cp -a "$REPO_DIR/home/." "$overlay/home/doris/"
    cp -a "$REPO_DIR/config/." "$overlay/home/doris/.config/"
    cp -a "$REPO_DIR/bin/." "$overlay/home/doris/bin/"
    cp -a "$REPO_DIR/local/share/scripts/." "$overlay/home/doris/.local/share/scripts/"
    cp -a "$REPO_DIR/Pictures/." "$overlay/home/doris/Pictures/"
    for asset in icons themes fonts; do
        mkdir -p "$overlay/usr/share/$asset"
        cp -a "$REPO_DIR/local/share/$asset/." "$overlay/usr/share/$asset/"
    done
    mkdir -p "$overlay/etc/modules-load.d" "$overlay/etc/sysctl.d" \
             "$overlay/etc/systemd/system/getty@.service.d" \
             "$overlay/etc/cron.d" "$overlay/usr/bin" \
             "$overlay/etc/NetworkManager/conf.d"
    cp -a "$REPO_DIR/hardening/nftables/nftables.conf" "$overlay/etc/nftables.conf"
    cp -a "$REPO_DIR/hardening/modules-load.d/ftp-helper.conf" \
        "$overlay/etc/modules-load.d/ftp-helper.conf"
    cp -a "$REPO_DIR"/hardening/sysctl.d/60-doris-*.conf "$overlay/etc/sysctl.d/"
    cp -a "$REPO_DIR/hardening/journald/journald.conf" "$overlay/etc/systemd/journald.conf"
    cp -a "$REPO_DIR/hardening/systemd/cpufreq-governor.service" \
        "$overlay/etc/systemd/system/cpufreq-governor.service"
    cp -a "$REPO_DIR/hardening/cron.d/debsecan" "$overlay/etc/cron.d/debsecan"
    cp -a "$REPO_DIR/hardening/loginfetch/loginfetch" "$overlay/usr/bin/loginfetch"
    cp -a "$REPO_DIR/hardening/loginfetch/getty-override.conf" \
        "$overlay/etc/systemd/system/getty@.service.d/override.conf"
    cp -a "$LIVE_DIR/config/network/00-doris-live-dns.conf" \
        "$overlay/etc/NetworkManager/conf.d/00-doris-live-dns.conf"
    mkdir -p "$overlay/etc/NetworkManager/dispatcher.d"
    cp -a "$LIVE_DIR/config/network/90-doris-live-dns-fallback" \
        "$overlay/etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback"
    chmod 755 "$overlay/etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback"
    chmod 755 "$overlay/usr/bin/loginfetch"
    find "$overlay" -type f -name '*.bak-*' -delete
    rm -f "$overlay/home/doris/.config/geany/session.conf"
    python3 - "$overlay/home/doris" <<'PY'
import os, re, sys
root = sys.argv[1]
for dirpath, _, filenames in os.walk(root):
    for name in filenames:
        path = os.path.join(dirpath, name)
        if os.path.islink(path) or os.access(path, os.X_OK):
            continue
        try:
            raw = open(path, 'rb').read()
        except OSError:
            continue
        if b'\0' in raw:
            continue
        try:
            text = raw.decode('utf-8')
        except UnicodeDecodeError:
            continue
        new = re.sub(r'\$USER\b', 'doris', text)
        new = re.sub(r'\$HOSTNAME\b', 'DORiS', new)
        if new != text:
            open(path, 'w', encoding='utf-8').write(new)
PY
    chmod -R +x "$overlay/home/doris/bin" "$overlay/home/doris/.local/share/scripts"
    chmod +x "$overlay/home/doris/.xinitrc" "$overlay/home/doris/.config/openbox/autostart"
    mkdir -p "$overlay/home/doris/.config/doris"
    DORIS_DIR="$REPO_DIR" DORIS_LIVE=true bash "$REPO_DIR/tools/mkwelcome.sh" \
        > "$overlay/home/doris/.config/doris/welcome.txt"
    if ! env DRY_RUN=true SUDO_USER=doris DORIS_TEST_HOME="$overlay/home/doris" \
        DORIS_DIR="$REPO_DIR" DORIS_LIVE=true DORIS_LIVE_HOSTNAME=DORiS \
        bash "$REPO_DIR/tools/gendoc.sh" \
        "$overlay/home/doris/what-it-is.md" >/dev/null; then
        echo "live/build.sh: failed to generate what-it-is.md" >&2
        exit 1
    fi
    [[ -s "$overlay/home/doris/what-it-is.md" ]] || {
        echo "live/build.sh: what-it-is.md is empty" >&2
        exit 1
    }
}

generate_package_lists
generate_overlay

START_STAMP="$(mktemp)"
trap 'rm -f "$START_STAMP"' EXIT
touch "$START_STAMP"
stale_umount

# Stage 1: bootstrap the trixie root.
echo "== live-build: bootstrap ($DIST/$ARCH) =="
lb bootstrap 2>&1 | tee build.log

# External HTTPS repos are configured before package install; the minimal
# bootstrap root lacks ca-certificates, so install it now (from Debian http).
if ! chroot "$LIVE_DIR/chroot" dpkg -s ca-certificates >/dev/null 2>&1; then
    chroot "$LIVE_DIR/chroot" env DEBIAN_FRONTEND=noninteractive apt-get update -qq
    chroot "$LIVE_DIR/chroot" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq ca-certificates
fi

# Stage 2: install packages and run chroot hooks.
echo "== live-build: chroot =="
lb chroot 2>&1 | tee -a build.log

# Stage 3: assemble the iso-hybrid with syslinux + GRUB EFI.
echo "== live-build: binary =="
lb binary 2>&1 | tee -a build.log

# Only adopt an ISO produced after this build started; a stale leftover file
# in live/ must never be renamed and shipped as the fresh result.
ISO_FILE="$(find "$LIVE_DIR" -maxdepth 1 -name '*.iso' -newer "$START_STAMP" \
    -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)"
[[ -n "$ISO_FILE" && -f "$ISO_FILE" ]] || {
    echo "live/build.sh: build produced no fresh ISO - see $LIVE_DIR/build.log" >&2
    exit 1
}

if [[ -n "$NAME" ]]; then
    FINAL="$OUT_DIR/${NAME}.iso"
else
    FINAL="$OUT_DIR/doris-live-${DIST}-$(date +%Y%m%d).iso"
fi
if [[ -e "$FINAL" ]]; then
    mkdir -p "$OUT_DIR/archive"
    archive_base="$OUT_DIR/archive/$(basename "$FINAL" .iso)-$(date +%H%M%S)"
    ARCHIVED="${archive_base}.iso"
    n=1
    while [[ -e "$ARCHIVED" ]]; do
        ARCHIVED="${archive_base}-${n}.iso"
        n=$((n + 1))
    done
    mv "$FINAL" "$ARCHIVED"
    echo "preserved previous output: $ARCHIVED"
fi
mv "$ISO_FILE" "$FINAL"
echo
echo "live disc built: $FINAL"
echo "size: $(du -h "$FINAL" | awk '{print $1}')"
