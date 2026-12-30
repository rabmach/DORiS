#!/usr/bin/env python3
# 2026 machiner opencode
"""Verify the DORiS live-disc QEMU captures and ISO payload.

Reads {bios,uefi}/manifest.json produced by qemu-capture.py, OCRs the named
screenshots, and asserts the boot screen, countdown, desktop welcome, DORiS
identity/config/bin payload, and absence of installer/memtest/persistence artifacts.
Exits non-zero with a clear reason on the first failed assertion.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import proof_contract as contract


def fail(msg: str) -> None:
    print(f"PROOF FAIL: {msg}", file=sys.stderr)
    raise SystemExit(1)


def norm(text: str) -> str:
    return re.sub(r"\s+", " ", text.lower()).strip()


def ocr(png: str, psm: int = 11, bottom_crop: bool = False) -> str:
    if not os.path.isfile(png) or os.path.getsize(png) == 0:
        fail(f"missing or empty screenshot: {png}")
    if bottom_crop:
        img = subprocess.run(
            ["convert", png, "-gravity", "south", "-crop", "100%x25%+0+0",
             "+repage", "-resize", "200%", "-colorspace", "Gray", "png:-"],
            check=True, capture_output=True)
        out = subprocess.run(
            ["tesseract", "stdin", "stdout", "--psm", str(psm)],
            input=img.stdout, check=True, capture_output=True)
    else:
        out = subprocess.run(
            ["tesseract", png, "stdout", "--psm", str(psm)],
            check=True, capture_output=True)
    return out.stdout.decode("utf-8", errors="replace")


def countdown(text: str) -> int | None:
    n = norm(text)
    m = re.search(r"(?:automatic boot in|executed automatically in)\s*(\d+)", n)
    return int(m.group(1)) if m else None


def entry_count(text: str) -> int:
    n = norm(text)
    return sum(len(re.findall(p, n)) for p in contract.BOOT_ENTRY_PATTERNS)


def load_manifest(outdir: str, mode: str) -> dict:
    path = os.path.join(outdir, mode, "manifest.json")
    if not os.path.isfile(path):
        fail(f"missing manifest: {path}")
    with open(path) as f:
        data = json.load(f)
    if data.get("mode") != mode:
        fail(f"{path}: mode mismatch")
    shots = {s["name"]: s for s in data.get("shots", [])}
    for name in contract.SHOTS:
        if name not in shots:
            fail(f"{path}: missing shot '{name}'")
        expected_time = contract.SHOTS[name]
        if abs(float(shots[name].get("time", -1)) - expected_time) > 0.01:
            fail(f"{path}: shot '{name}' time {shots[name].get('time')} != contract {expected_time}")
    typed = data.get("typed")
    if not isinstance(typed, dict) or typed.get("text") != contract.RUNTIME_CMD:
        fail(f"{path}: runtime command does not match proof contract")
    if abs(float(typed.get("at", -1)) - contract.RUNTIME_AT) > 0.01:
        fail(f"{path}: runtime command time does not match proof contract")
    return shots


def check_iso_tree(tree: str) -> None:
    if re.search(r"(^|/)(install|memtest)([./]|$)|debian-installer", tree, re.I):
        fail("ISO directory listing contains installer/memtest artifacts")
    if "persistence" in tree.lower():
        fail("ISO directory listing contains persistence artifacts")
    for unwanted in ("/isolinux/menu.cfg", "/isolinux/utilities.cfg", "/isolinux/hdt.c32"):
        if unwanted in tree.lower():
            fail(f"ISO directory listing contains unused generated isolinux file: {unwanted}")


def extract_boot_configs(iso: str, tmp: str) -> dict[str, str]:
    configs: dict[str, str] = {}
    for src, dst in (
        ("/isolinux/isolinux.cfg", "isolinux.cfg"),
        ("/isolinux/live.cfg", "live.cfg"),
        ("/boot/grub/grub.cfg", "grub.cfg"),
    ):
        dest = os.path.join(tmp, dst)
        subprocess.run(
            ["xorriso", "-osirrox", "on", "-indev", iso, "-extract", src, dest],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        with open(dest) as f:
            configs[dst] = f.read()
    return configs


def check_boot_configs(configs: dict[str, str]) -> None:
    boot_raw = "".join(configs.values())
    boot_text = boot_raw.lower()
    if "persistence" in boot_text:
        fail("boot configuration contains a persistence option")
    if "boot=live" not in boot_text or "username=doris" not in boot_text or "autologin" not in boot_text:
        fail("boot configuration missing boot=live / username=doris / autologin")
    if "hostname=DORiS" not in boot_raw:
        fail("boot configuration missing hostname=DORiS")
    if not re.search(rf"(?m)^set timeout={contract.GRUB_TIMEOUT}$", configs["grub.cfg"]):
        fail(f"GRUB boot configuration does not set timeout={contract.GRUB_TIMEOUT}")
    if f'menuentry "{contract.BOOT_ENTRY_LABEL}"' not in configs["grub.cfg"]:
        fail(f"GRUB boot configuration missing {contract.BOOT_ENTRY_LABEL!r} entry")
    if not re.search(rf"(?m)^timeout {contract.SYSLINUX_TIMEOUT}$", configs["isolinux.cfg"]):
        fail(f"syslinux boot configuration does not set timeout={contract.SYSLINUX_TIMEOUT} (10s)")
    if len(re.findall(r"(?m)^menuentry ", configs["grub.cfg"])) != 1:
        fail("GRUB boot configuration does not have exactly one menu entry")
    if len(re.findall(r"(?m)^label live-", configs["live.cfg"])) != 1:
        fail("syslinux boot configuration does not have exactly one live label")


def extract_squashfs(iso: str, tmp: str) -> str:
    fs = os.path.join(tmp, "filesystem.squashfs")
    subprocess.run(
        ["xorriso", "-osirrox", "on", "-indev", iso, "-extract",
         "/live/filesystem.squashfs", fs],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return fs


def check_squashfs(fs: str) -> None:
    listing = subprocess.run(
        ["unsquashfs", "-ll", fs], check=True, capture_output=True, text=True).stdout
    if re.search(r"(^|/)install/(vmlinuz|initrd)|(^|/)memtest86?(\+)?(\.bin|\.efi)?$", listing, re.M):
        fail("squashfs payload contains installer/memtest paths")
    status = subprocess.run(
        ["unsquashfs", "-cat", fs, "var/lib/dpkg/status"],
        check=True, capture_output=True, text=True).stdout
    for pkg in ("debian-installer", "memtest86+", "memtest86"):
        if re.search(rf"^Package: {re.escape(pkg)}$", status, re.M):
            fail(f"squashfs payload has installer package: {pkg}")
    if re.search(r"(^|/)(persistence(\.conf)?|etc/live-persistence|live/persistence)$", listing, re.M):
        fail("squashfs payload contains persistence artifacts")

    def cat(path: str) -> str:
        p = subprocess.run(["unsquashfs", "-cat", fs, path],
                           capture_output=True, text=True)
        if p.returncode != 0:
            fail(f"squashfs payload missing required DORiS file: {path}")
        return p.stdout

    passwd = cat("etc/passwd")
    if not re.search(r"^doris:", passwd, re.M):
        fail("squashfs payload missing live user doris")
    if "doris ALL=(ALL) NOPASSWD:ALL" not in cat("etc/sudoers.d/doris"):
        fail("squashfs payload missing passwordless sudo for doris")
    profile = cat("home/doris/.profile")
    if "startx" not in profile or "/dev/tty1" not in profile:
        fail("squashfs payload .profile missing tty1 startx autostart")
    welcome = cat("home/doris/.config/doris/welcome.txt")
    if "welcome back to your DORiS desktop" not in welcome or "Later, bitches!" not in welcome:
        fail("squashfs payload welcome.txt not generated from DORiS kit")
    if "LIVE TRY-IT SESSION - RAM-only" not in welcome:
        fail("squashfs payload welcome.txt missing live-session context")
    if "Live hardening: default-deny nftables" not in welcome:
        fail("squashfs payload welcome.txt missing live hardening wiring")
    if "TIMEZONE" not in welcome or "timedatectl set-timezone" not in welcome:
        fail("squashfs payload welcome.txt missing live timezone warning/remedy")
    if re.search(r"192\.168\.1\.1|nftables firewall|pinned to your trusted router", welcome):
        fail("squashfs payload welcome.txt contains host DNS or un-applied hardening claims")
    rcxml = cat("home/doris/.config/openbox/rc.xml")
    if "$USER" in rcxml or "/home/doris/bin/" not in rcxml:
        fail("squashfs payload rc.xml tokens not resolved to doris")
    if "doris-welcome" not in cat("home/doris/.config/openbox/autostart"):
        fail("squashfs payload openbox autostart missing doris-welcome")
    dnsconf = cat("etc/NetworkManager/conf.d/00-doris-live-dns.conf")
    if "dns=default" not in dnsconf or "rc-manager=file" not in dnsconf:
        fail("squashfs payload live DNS config missing dns=default/rc-manager=file")
    dnsfb = cat("etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback")
    if "nameserver 9.9.9.9" not in dnsfb or "route show default" not in dnsfb:
        fail("squashfs payload live DNS fallback missing gateway/pub resolver logic")
    for pkg in ("dbus-user-session", "systemd-timesyncd", "gvfs-backends", "gvfs-daemons", "udisks2"):
        if f"Package: {pkg}\nStatus: install ok installed" not in status:
            fail(f"squashfs payload missing required desktop package: {pkg}")
    doc = cat("home/doris/what-it-is.md")
    if "# what it is" not in doc or "*for doris at DORiS - " not in doc:
        fail("squashfs payload what-it-is.md not generated for doris@DORiS")
    if "live try-it session (RAM-only)" not in doc:
        fail("squashfs payload what-it-is.md missing live-session context")
    if "DNS mode: router" in doc or "machine knows the router" in doc:
        fail("squashfs payload what-it-is.md contains host network posture")
    if not re.search(r"^-rwx.*squashfs-root/home/doris/bin/doris-theme$", listing, re.M):
        fail("squashfs payload missing executable ~/bin/doris-theme")
    if re.search(r"squashfs-root/home/doris/.*\.bak-", listing):
        fail("squashfs payload home contains backup files")
    if re.search(r"squashfs-root/home/doris/\.config/geany/session\.conf$", listing, re.M):
        fail("squashfs payload contains developer Geany session state")


def check_iso(iso: str) -> None:
    tree = subprocess.run(["isoinfo", "-f", "-i", iso],
                          check=True, capture_output=True).stdout.decode("utf-8", errors="replace")
    check_iso_tree(tree)
    tmp = tempfile.mkdtemp(prefix="doris-proof-")
    try:
        check_boot_configs(extract_boot_configs(iso, tmp))
        check_squashfs(extract_squashfs(iso, tmp))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def check_captures(outdir: str) -> None:
    for mode in ("bios", "uefi"):
        shots = load_manifest(outdir, mode)
        early = shots["menu-early"]["png"]
        late = shots["menu-late"]["png"]
        early_text = ocr(early, psm=6) + "\n" + ocr(early, psm=7, bottom_crop=True)
        late_text = ocr(late, psm=6) + "\n" + ocr(late, psm=7, bottom_crop=True)

        if contract.BLURB.lower() not in norm(early_text) or contract.BLURB.lower() not in norm(late_text):
            fail(f"{mode}: boot screen welcome blurb missing (expected: {contract.BLURB!r})")
        n_entries = entry_count(early_text)
        if n_entries != 1:
            fail(f"{mode}: expected exactly one DORiS boot entry, found {n_entries}")
        for label, text in (("early", early_text), ("late", late_text)):
            m = re.search(contract.FORBIDDEN_MENU, norm(text), re.I)
            if m:
                fail(f"{mode}: forbidden menu word on boot screen ({label}): {m.group(0)!r}")

        c_early = countdown(early_text)
        c_late = countdown(late_text)
        if c_early is None or c_late is None:
            fail(f"{mode}: countdown not found on boot screen (early={c_early}, late={c_late})")
        expected_drop = float(shots["menu-late"]["time"]) - float(shots["menu-early"]["time"])
        if not (0 <= c_late < c_early <= 10):
            fail(f"{mode}: countdown not within 10s (early={c_early}, late={c_late})")
        if abs((c_early - c_late) - expected_drop) > 1:
            fail(f"{mode}: countdown did not decrease at 1s/s (early={c_early}, late={c_late}, delta={expected_drop}s)")
        print(f"  ok: {mode} boot screen blurb, single entry, countdown {c_early}s -> {c_late}s")

        desktop_text = norm(ocr(shots["desktop"]["png"], psm=6))
        for marker in contract.WELCOME_MARKERS:
            if marker.lower() not in desktop_text:
                fail(f"{mode}: DORiS welcome marker missing on desktop: {marker!r}")
        print(f"  ok: {mode} desktop shows DORiS welcome")

        runtime_text = ocr(shots["runtime"]["png"], psm=6)
        runtime_lines = {
            re.sub(r"\s+", "", line).lower()
            for line in runtime_text.splitlines()
        }
        for marker, label in (
            (f"user{contract.USERNAME}host{contract.HOSTNAME.lower()}sudo{contract.SUDO_EXPECT}",
             "auto-login identity/sudo"),
            ("nft", "nftables default-deny rules"),
            ("kptr2dmesg1", "DORiS sysctls"),
            ("journal", "journald cap"),
            ("login", "loginfetch banner"),
            ("notify", "notification autostart"),
            ("net", "live networking"),
            ("dns", "live DNS resolver"),
            ("dnsok", "live DNS fallback writes gateway first"),
            ("fm", "x-file-manager -> thunar"),
            ("te", "x-text-editor -> sublime_text"),
            ("dnsfb", "live DNS fallback script installed"),
            ("ntp", "systemd-timesyncd enabled"),
            ("themecron", "live theme-flip cron installed + cron active"),
            ("dusbus", "dbus-user-session installed"),
            ("sbus", "session D-Bus socket"),
            ("usermgr", "systemd user manager"),
            ("volmon", "gvfs udisks2 volume monitor + udisksd"),
        ):
            if marker not in runtime_lines:
                fail(f"{mode}: runtime probe missing {label} (expected line {marker!r})")
        print(f"  ok: {mode} runtime identity/sudo, hardening, and networking")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", default="")
    ap.add_argument("--outdir", required=True)
    ap.add_argument("--captures-only", action="store_true",
                    help="verify capture assertions only (used by proof-selftest.py)")
    args = ap.parse_args()

    if not args.captures_only:
        if not args.iso:
            fail("--iso is required unless --captures-only is used")
        if not os.path.isfile(args.iso):
            fail(f"ISO not found: {args.iso}")
        check_iso(args.iso)
        print("  ok: ISO has no installer/memtest/persistence artifacts")

    check_captures(args.outdir)
    print("PROOF OK: live disc behavior verified")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
