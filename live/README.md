# DORiS live try-it disc

An optional, ephemeral live disc built from this kit — for trying the real
DORiS desktop on any amd64 machine without installing Debian or using QEMU.
It is **not** an installer and does not replace `restore.sh` / `user-setup.sh`
as the way to build a permanent DORiS machine.

- Single custom boot entry + welcome blurb, 10-second automatic boot.
- Auto-login as `doris` (no password, passwordless sudo), RAM-only session.
- Full DORiS Openbox desktop: core package set, DORiS configs/dotfiles/bin,
  themes/icons/wallpapers, panel, keybinds, generated first-login welcome and
  `~/what-it-is.md`.
- Live hardening/tweaks: default-deny nftables, journald caps, DORiS sysctl
  drop-ins, loginfetch tty banner, Ctrl+Alt+Backspace, CPU governor service,
  notification autostart; networking comes up via NetworkManager.
- Live DNS fallback to `9.9.9.9` only when NetworkManager/DHCP supplies no
  nameserver; live welcome warns that the session starts in UTC with a
  `timedatectl set-timezone` remedy; `systemd-timesyncd` enabled; live
  theme-flip crontab installed for the demo.
- No debian-installer, no memtest, no persistence.

See `.scratch/live-disc/spec.md` for the full spec and tracker.

## Build

Host prerequisites (Debian trixie build host):

```sh
sudo apt-get install -y live-build debootstrap xorriso squashfs-tools \
  isolinux syslinux-common mtools grub-efi-amd64-bin grub-efi-ia32-bin \
  grub-pc-bin librsvg2-bin appstream dctrl-tools python3
```

Build the ISO (needs network/apt for Debian and the Mozilla/Helium/Sublime
repos; the resulting disc works offline):

```sh
sudo ./live/build.sh --clean
```

Output: `live/output/doris-live-trixie-YYYYMMDD.iso`.

## Boot

- QEMU: `qemu-system-x86_64 -m 2048 -enable-kvm -cpu host -cdrom live/output/doris-live-trixie-YYYYMMDD.iso -boot d`
  (or use `live/tests/boot-qemu.sh` for the automated BIOS+UEFI proof).
- Real hardware: write the ISO to a USB stick (`sudo dd if=... of=/dev/sdX bs=4M status=progress conv=fsync`) and boot it; nothing is installed or persisted.

## Test

Static gates (fast, no network/QEMU):

```sh
bash live/tests/static.sh
bash live/tests/static-selftest.sh
bash live/tests/build-selftest.sh
bash tools/selftest.sh
```

QEMU boot proof (BIOS + UEFI; asserts boot screen, live desktop/welcome, DORiS payload, and ISO contents):

```sh
sudo apt-get install -y qemu-system-x86 ovmf imagemagick genisoimage \
  tesseract-ocr python3 xorriso squashfs-tools fonts-dejavu-core
bash live/tests/boot-qemu.sh
```

The proof is self-verifying: it OCRs the named screenshots and inspects the
ISO/squashfs payload, failing loudly on a wrong blurb, duplicate menu entry,
countdown mismatch, missing desktop welcome, wrong runtime identity/sudo,
missing active hardening/networking, missing DORiS user/config/bin/doc, or
stray installer/persistence artifact. Its negative controls are exercised
with:

```sh
python3 live/tests/proof-selftest.py
```

`tesseract-ocr` is a proof-host tool only; it is not installed in the live image.
