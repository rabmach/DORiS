#!/usr/bin/env python3
# 2026 machiner opencode
"""Negative-control selftest for proof-check.py capture assertions.

Builds synthetic screenshot fixtures (ImageMagick + tesseract, no QEMU/ISO),
proves the good fixture passes, then proves each broken fixture is rejected.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import proof_contract as contract

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
PROOF_CHECK = os.path.join(HERE, "proof-check.py")


def make_image(path: str, lines: list[tuple[int, str]]) -> None:
    cmd = ["convert", "-size", "800x1100", "xc:black", "-fill", "white",
           "-font", FONT, "-pointsize", "22"]
    for y, text in lines:
        cmd += ["-annotate", f"+40+{y}", text]
    cmd.append(path)
    subprocess.run(cmd, check=True)


def menu_lines(blurb: str, entries: list[str], countdown: int) -> list[tuple[int, str]]:
    lines = [(120, blurb)]
    y = 200
    for entry in entries:
        lines.append((y, entry))
        y += 40
    lines.append((400, f"Automatic boot in {countdown} seconds..."))
    return lines


def write_manifest(outdir: str, mode: str, images: dict[str, str]) -> None:
    shots = [
        contract.shot_entry(name, contract.SHOTS[name], images[name])
        for name in contract.SHOTS
    ]
    manifest = contract.manifest(
        mode, "fixture.iso", "tcg", shots,
        typed=contract.typed_event(contract.RUNTIME_CMD, contract.RUNTIME_AT),
    )
    with open(os.path.join(outdir, mode, "manifest.json"), "w") as f:
        json.dump(manifest, f)


def make_fixture(root: str, *, blurb: str = contract.BLURB,
                 entries: list[str] | None = None,
                 countdown_early: int = 4, countdown_late: int = 1,
                 desktop_lines: list[tuple[int, str]] | None = None,
                 runtime_lines: list[tuple[int, str]] | None = None) -> None:
    entries = entries if entries is not None else ["Boot DORiS Live"]
    if desktop_lines is None:
        desktop_lines = [
            (120, "welcome back to your DORiS desktop."),
            (180, "HANDY KEYBINDS"),
            (240, "Later, bitches!"),
            (300, "(press any key to continue)"),
        ]
    if runtime_lines is None:
        runtime_lines = [
            (80, f"doris@DORiS:~$ {contract.RUNTIME_CMD}"),
            (130, f"USER {contract.USERNAME} HOST {contract.HOSTNAME} SUDO {contract.SUDO_EXPECT}"),
            (180, "NFT"),
            (230, "KPTR 2 DMESG 1"),
            (280, "JOURNAL"),
            (330, "LOGIN"),
            (380, "NOTIFY"),
            (430, "NET"),
            (480, "DNS"),
            (530, "FM"),
            (580, "TE"),
            (630, "DUSBUS"),
            (680, "SBUS"),
            (730, "USERMGR"),
            (780, "VOLMON"),
            (830, "DNSFB"),
            (880, "NTP"),
            (930, "THEMECRON"),
            (980, "DNSOK"),
        ]
    for mode in ("bios", "uefi"):
        d = os.path.join(root, mode)
        os.makedirs(d, exist_ok=True)
        images = {
            "menu-early": os.path.join(d, f"{mode}-menu-early.png"),
            "menu-late": os.path.join(d, f"{mode}-menu-late.png"),
            "desktop": os.path.join(d, f"{mode}-desktop.png"),
            "runtime": os.path.join(d, f"{mode}-runtime.png"),
        }
        make_image(images["menu-early"], menu_lines(blurb, entries, countdown_early))
        make_image(images["menu-late"], menu_lines(blurb, entries, countdown_late))
        make_image(images["desktop"], desktop_lines)
        make_image(images["runtime"], runtime_lines)
        write_manifest(root, mode, images)


def run_proof(outdir: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, PROOF_CHECK, "--captures-only", "--outdir", outdir],
        capture_output=True, text=True)


def make_iso_fixture(work: str, name: str, *, extra_tree: str | None = None,
                     extra_fs: str | None = None,
                     extra_status: str = "",
                     omit_packages: tuple[str, ...] = (),
                     override_fs: dict[str, str | None] | None = None) -> str:
    root = os.path.join(work, name)
    tree = os.path.join(root, "tree")
    fs = os.path.join(root, "fs")
    os.makedirs(os.path.join(tree, "isolinux"), exist_ok=True)
    os.makedirs(os.path.join(tree, "boot", "grub"), exist_ok=True)
    os.makedirs(os.path.join(tree, "live"), exist_ok=True)
    os.makedirs(os.path.join(fs, "var", "lib", "dpkg"), exist_ok=True)
    with open(os.path.join(tree, "isolinux", "isolinux.cfg"), "w") as f:
        f.write("default vesamenu.c32\nprompt 0\ntimeout 100\n"
                "menu title Welcome to DORiS - bespoke digs for your Debian rig\n"
                "include stdmenu.cfg\ninclude live.cfg\n")
    with open(os.path.join(tree, "isolinux", "live.cfg"), "w") as f:
        f.write("label live-amd64\n\tmenu label ^Boot DORiS Live\n"
                "\tmenu default\n\tlinux /live/vmlinuz\n"
                "\tinitrd /live/initrd.img\n"
                "\tappend boot=live components username=doris hostname=DORiS autologin quiet\n")
    with open(os.path.join(tree, "boot", "grub", "grub.cfg"), "w") as f:
        f.write('set timeout=10\nset default=0\n'
                'menuentry "Boot DORiS Live" --hotkey=l {\n'
                '\tlinux /live/vmlinuz boot=live components username=doris hostname=DORiS autologin quiet findiso=${iso_path}\n'
                '\tinitrd /live/initrd.img\n}\n')
    base_pkgs = ("bash", "dbus-user-session", "systemd-timesyncd", "gvfs-backends", "gvfs-daemons", "udisks2")
    with open(os.path.join(fs, "var", "lib", "dpkg", "status"), "w") as f:
        for pkg in base_pkgs:
            if pkg not in omit_packages:
                f.write(f"Package: {pkg}\nStatus: install ok installed\n\n")
        f.write(extra_status)
    fs_files = {
        "etc/passwd": "root:x:0:0:root:/root:/bin/bash\ndoris:x:1000:1000:DORiS:/home/doris:/bin/bash\n",
        "etc/sudoers.d/doris": "doris ALL=(ALL) NOPASSWD:ALL\n",
        "etc/NetworkManager/conf.d/00-doris-live-dns.conf": "[main]\ndns=default\nrc-manager=file\n",
        "etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback": "#!/bin/sh\n# ip -4 route show default\nprintf 'nameserver 9.9.9.9\\n'\n",
        "home/doris/.profile": "if [ -z \"${DISPLAY}\" ] && [ \"$(tty)\" = \"/dev/tty1\" ]; then startx; fi\n",
        "home/doris/.config/doris/welcome.txt": "welcome back to your DORiS desktop.\nLIVE TRY-IT SESSION - RAM-only, nothing here persists after reboot.\nLive hardening: default-deny nftables, journald caps, DORiS sysctls, loginfetch.\nTIMEZONE - this live session starts in UTC. Set yours with: sudo timedatectl set-timezone America/New_York\nLater, bitches!\n",
        "home/doris/.config/openbox/rc.xml": "<command>/home/doris/bin/doris-theme</command>\n",
        "home/doris/.config/openbox/autostart": "(sleep 10s && exec $HOME/bin/doris-welcome) &\n",
        "home/doris/what-it-is.md": "# what it is\n\n*for doris at DORiS - Dec 23 2026 · live try-it session (RAM-only) · DORiS v2.2*\n",
        "home/doris/bin/doris-theme": "#!/bin/sh\n",
    }
    if override_fs:
        for path, content in override_fs.items():
            if content is None:
                fs_files.pop(path, None)
            else:
                fs_files[path] = content
    for rel, content in fs_files.items():
        dest = os.path.join(fs, rel)
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "w") as f:
            f.write(content)
        if rel.endswith("/doris-theme"):
            os.chmod(dest, 0o755)
    if extra_tree:
        p = os.path.join(tree, extra_tree)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write("artifact\n")
    if extra_fs:
        p = os.path.join(fs, extra_fs)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w") as f:
            f.write("artifact\n")
    squash = os.path.join(tree, "live", "filesystem.squashfs")
    subprocess.run(["mksquashfs", fs, squash, "-noappend", "-quiet"],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    iso = os.path.join(root, f"{name}.iso")
    subprocess.run(["xorriso", "-as", "mkisofs", "-o", iso, "-R", "-J", tree],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return iso


def run_full_proof(iso: str, outdir: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, PROOF_CHECK, "--iso", iso, "--outdir", outdir],
        capture_output=True, text=True)


def expect_pass(outdir: str, label: str) -> None:
    p = run_proof(outdir)
    if p.returncode != 0:
        print(f"  HARD: {label} fixture failed:\n{p.stdout}\n{p.stderr}", file=sys.stderr)
        raise SystemExit(1)
    print(f"  ok: {label} fixture passes")


def expect_fail(outdir: str, label: str) -> None:
    p = run_proof(outdir)
    if p.returncode == 0:
        print(f"  HARD: {label} fixture was not rejected", file=sys.stderr)
        raise SystemExit(1)
    print(f"  ok: {label} fixture rejected")


def main() -> int:
    for tool in ("convert", "tesseract", "mksquashfs", "xorriso"):
        if shutil.which(tool) is None:
            print(f"proof-selftest: missing {tool}", file=sys.stderr)
            return 1
    work = tempfile.mkdtemp(prefix="doris-proof-selftest-")
    try:
        good = os.path.join(work, "good")
        make_fixture(good)
        expect_pass(good, "good")

        bad = os.path.join(work, "bad-blurb")
        shutil.copytree(good, bad)
        make_fixture(bad, blurb="Welcome to Some Other Disc")
        expect_fail(bad, "wrong blurb")

        bad = os.path.join(work, "bad-duplicate-entry")
        shutil.copytree(good, bad)
        make_fixture(bad, entries=["Boot DORiS Live", "Boot DORiS Live"])
        expect_fail(bad, "duplicate boot entry")

        bad = os.path.join(work, "bad-generic-entry")
        shutil.copytree(good, bad)
        make_fixture(bad, entries=["Live system (amd64)"])
        expect_fail(bad, "generic non-DORiS boot entry")

        bad = os.path.join(work, "bad-countdown")
        shutil.copytree(good, bad)
        make_fixture(bad, countdown_early=4, countdown_late=3)
        expect_fail(bad, "countdown rate mismatch")

        bad = os.path.join(work, "bad-welcome")
        shutil.copytree(good, bad)
        make_fixture(bad, desktop_lines=[(120, "some other desktop")])
        expect_fail(bad, "wrong desktop welcome")

        bad = os.path.join(work, "bad-runtime-identity")
        shutil.copytree(good, bad)
        make_fixture(bad, runtime_lines=[
            (100, f"doris@DORiS:~$ {contract.RUNTIME_CMD}"),
            (160, "USER someone HOST DORiS SUDO root"),
        ])
        expect_fail(bad, "wrong runtime identity")

        bad = os.path.join(work, "bad-runtime-sudo")
        shutil.copytree(good, bad)
        make_fixture(bad, runtime_lines=[
            (100, f"doris@DORiS:~$ {contract.RUNTIME_CMD}"),
            (160, "USER doris HOST DORiS SUDO permission denied"),
        ])
        expect_fail(bad, "wrong runtime sudo")

        bad = os.path.join(work, "bad-runtime-usability")
        shutil.copytree(good, bad)
        make_fixture(bad, runtime_lines=[
            (80, f"doris@DORiS:~$ {contract.RUNTIME_CMD}"),
            (130, f"USER {contract.USERNAME} HOST {contract.HOSTNAME} SUDO {contract.SUDO_EXPECT}"),
            (180, "NFT"), (230, "KPTR 2 DMESG 1"), (280, "JOURNAL"),
            (330, "LOGIN"), (380, "NOTIFY"), (430, "NET"),
        ])
        expect_fail(bad, "missing runtime DNS/alternatives/packages")

        bad = os.path.join(work, "bad-runtime-hardening")
        shutil.copytree(good, bad)
        make_fixture(bad, runtime_lines=[
            (80, f"doris@DORiS:~$ {contract.RUNTIME_CMD}"),
            (130, f"USER {contract.USERNAME} HOST {contract.HOSTNAME} SUDO {contract.SUDO_EXPECT}"),
            (180, "NET"),
        ])
        expect_fail(bad, "missing runtime hardening proof")



        iso = make_iso_fixture(work, "iso-good")
        p = run_full_proof(iso, good)
        if p.returncode != 0:
            print(f"  HARD: good ISO fixture failed:\n{p.stdout}\n{p.stderr}", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: good ISO fixture passes")

        iso = make_iso_fixture(work, "iso-missing-dbus-user-session",
                               omit_packages=("dbus-user-session",))
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: missing dbus-user-session fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: missing dbus-user-session fixture rejected")

        iso = make_iso_fixture(work, "iso-missing-dns-conf",
                               override_fs={"etc/NetworkManager/conf.d/00-doris-live-dns.conf": None})
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: missing live DNS config fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: missing live DNS config fixture rejected")

        iso = make_iso_fixture(work, "iso-installer", extra_tree="install/vmlinuz")
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: installer artifact fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: installer artifact fixture rejected")

        iso = make_iso_fixture(work, "iso-installer-pkg",
                               extra_status="Package: debian-installer\n")
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: installer package fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: installer package fixture rejected")

        iso = make_iso_fixture(work, "iso-persistence", extra_fs="persistence")
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: persistence artifact fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: persistence artifact fixture rejected")

        iso = make_iso_fixture(work, "iso-no-sudo",
                               override_fs={"etc/sudoers.d/doris": None})
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: missing sudoers fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: missing sudoers fixture rejected")

        iso = make_iso_fixture(work, "iso-no-welcome",
                               override_fs={"home/doris/.config/doris/welcome.txt": None})
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: missing welcome fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: missing welcome fixture rejected")

        iso = make_iso_fixture(work, "iso-no-doc",
                               override_fs={"home/doris/what-it-is.md": None})
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: missing what-it-is fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: missing what-it-is fixture rejected")

        iso = make_iso_fixture(work, "iso-dev-session",
                               extra_fs="home/doris/.config/geany/session.conf")
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: developer session fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: developer session fixture rejected")

        iso = make_iso_fixture(work, "iso-host-welcome",
                               override_fs={"home/doris/.config/doris/welcome.txt":
                                            "welcome back to your DORiS desktop.\nLater, bitches!\nDNS: pinned to your trusted router (192.168.1.1).\n"})
        p = run_full_proof(iso, good)
        if p.returncode == 0:
            print("  HARD: host-posture welcome fixture was not rejected", file=sys.stderr)
            raise SystemExit(1)
        print("  ok: host-posture welcome fixture rejected")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("proof selftest OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
