#!/usr/bin/env python3
# 2026 machiner opencode
"""Boot a DORiS live ISO under QEMU, capture named screenshots, write manifest.

Usage:
  python3 live/tests/qemu-capture.py --iso path.iso --mode bios|uefi --outdir DIR

Shot names/times, key actions, and the runtime probe command come from
proof_contract.py.

Uses QMP screendump (no guest agent) and writes outdir/manifest.json with the
captured shot paths. Requires qemu-system-x86_64, OVMF for uefi, ImageMagick
convert for PNG, and python3.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import proof_contract as contract

SHIFTED = {
    "_": "shift-minus", "+": "shift-equal", ":": "shift-semicolon",
    '"': "shift-apostrophe", "<": "shift-comma", ">": "shift-dot",
    "?": "shift-slash", "!": "shift-1", "@": "shift-2", "#": "shift-3",
    "$": "shift-4", "%": "shift-5", "^": "shift-6", "&": "shift-7",
    "*": "shift-8", "(": "shift-9", ")": "shift-0",
}
KEYMAP = {
    " ": "spc", "-": "minus", ".": "dot", "/": "slash", "=": "equal",
    ";": "semicolon", "'": "apostrophe", ",": "comma", "[": "bracket_left",
    "]": "bracket_right", "\\": "backslash", "`": "grave_accent",
    "~": "shift-grave", "|": "shift-backslash",
}
KEYMAP.update(SHIFTED)


def kvm_available() -> bool:
    return os.path.exists("/dev/kvm") and os.access("/dev/kvm", os.R_OK | os.W_OK)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--iso", required=True)
    ap.add_argument("--mode", choices=["bios", "uefi"], default="bios")
    ap.add_argument("--outdir", required=True)
    ap.add_argument("--memory", default="2048")
    ap.add_argument("--cpus", default="1")
    ap.add_argument("--accel", choices=["auto", "kvm", "tcg"], default="auto")
    args = ap.parse_args()

    iso = os.path.abspath(args.iso)
    outdir = os.path.abspath(args.outdir)
    if not os.path.isfile(iso):
        print(f"qemu-capture: ISO not found: {iso}", file=sys.stderr)
        return 1
    os.makedirs(outdir, exist_ok=True)

    shots = sorted(contract.SHOTS.items(), key=lambda item: item[1])
    events: list[tuple[float, str, str | None]] = [
        (t, "shot", name) for name, t in shots
    ]
    events += [(at, "key", combo) for _, at, combo in contract.KEY_ACTIONS]
    events.append((contract.RUNTIME_AT, "type", contract.RUNTIME_CMD))
    events.sort(key=lambda e: (e[0], 0 if e[1] == "shot" else 1))

    accel = args.accel
    if accel == "auto":
        accel = "kvm" if kvm_available() else "tcg"
    if accel == "kvm" and not kvm_available():
        print("qemu-capture: KVM requested but /dev/kvm is not usable", file=sys.stderr)
        return 1

    tmp = tempfile.mkdtemp(prefix="doris-qemu-")
    qmp_sock = os.path.join(tmp, "qmp.sock")
    serial_log = os.path.join(outdir, "serial.log")

    cmd = [
        "qemu-system-x86_64",
        "-m", args.memory, "-smp", args.cpus,
        "-display", "none", "-no-reboot",
        "-qmp", f"unix:{qmp_sock},server=on,wait=off",
        "-serial", f"file:{serial_log}",
    ]
    if accel == "kvm":
        cmd += ["-enable-kvm", "-cpu", "host"]
    else:
        cmd += ["-accel", "tcg", "-cpu", "max"]

    if args.mode == "uefi":
        code = "/usr/share/OVMF/OVMF_CODE_4M.fd"
        vars_src = "/usr/share/OVMF/OVMF_VARS_4M.fd"
        if not os.path.isfile(code) or not os.path.isfile(vars_src):
            print("qemu-capture: OVMF firmware not found", file=sys.stderr)
            return 1
        vars_file = os.path.join(outdir, "OVMF_VARS.fd")
        shutil.copyfile(vars_src, vars_file)
        cmd += [
            "-drive", f"if=pflash,format=raw,readonly=on,file={code}",
            "-drive", f"if=pflash,format=raw,file={vars_file}",
            "-drive", f"file={iso},format=raw,media=cdrom,readonly=on",
            "-boot", "d",
        ]
    else:
        cmd += ["-cdrom", iso, "-boot", "d"]

    err_path = os.path.join(outdir, "qemu.err")
    manifest = contract.manifest(
        args.mode, iso, accel, [],
        typed=contract.typed_event(contract.RUNTIME_CMD, contract.RUNTIME_AT),
    )
    sock = None
    f = None
    err_f = open(err_path, "w")
    proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=err_f)
    try:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        deadline = time.time() + 15
        while True:
            try:
                sock.connect(qmp_sock)
                break
            except OSError:
                if time.time() > deadline:
                    raise RuntimeError("QMP socket did not appear")
                time.sleep(0.1)
        f = sock.makefile("rwb", buffering=0)

        def recv():
            line = f.readline()
            if not line:
                raise RuntimeError("QMP closed")
            return json.loads(line.decode())

        recv()  # greeting
        f.write(b'{"execute":"qmp_capabilities"}\n')
        while True:
            msg = recv()
            if "return" in msg or "error" in msg:
                break

        def qmp_cmd(payload):
            f.write(json.dumps(payload).encode() + b"\n")
            while True:
                msg = recv()
                if "return" in msg or "error" in msg:
                    if "error" in msg:
                        print(f"qemu-capture: QMP error: {msg['error']}", file=sys.stderr)
                    return msg

        def type_text(text: str):
            for ch in text:
                if ch == "\n":
                    key = "ret"
                elif ch.isupper():
                    key = "shift-" + ch.lower()
                else:
                    key = KEYMAP.get(ch, ch)
                qmp_cmd({"execute": "human-monitor-command",
                         "arguments": {"command-line": f"sendkey {key}"}})
                time.sleep(0.03)

        start = time.time()
        for t, kind, payload in events:
            wait = t - (time.time() - start)
            if wait > 0:
                time.sleep(wait)
            if proc.poll() is not None:
                raise RuntimeError(f"QEMU exited early with code {proc.returncode}")
            if kind == "key":
                qmp_cmd({"execute": "send-key",
                         "arguments": {
                             "keys": [
                                 {"type": "qcode", "data": key}
                                 for key in payload.split("-")
                             ],
                             "hold-time": 100,
                         }})
                continue
            if kind == "type":
                type_text(payload + "\n")
                continue

            name = payload
            stamp = time.time_ns()
            ppm = os.path.join(outdir, f"{args.mode}-{name}-{stamp}.ppm")
            qmp_cmd({"execute": "screendump", "arguments": {"filename": ppm}})
            if not os.path.exists(ppm):
                raise RuntimeError(f"screendump did not produce {ppm}")
            png = ppm[:-4] + ".png"
            subprocess.run(["convert", ppm, png], check=True,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            manifest["shots"].append(contract.shot_entry(name, t, png, ppm))
            print(f"captured {png}")

        try:
            f.write(b'{"execute":"quit"}\n')
        except OSError:
            pass
        proc.wait(timeout=10)
    finally:
        if f is not None:
            f.close()
        if sock is not None:
            sock.close()
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
        err_f.close()
        shutil.rmtree(tmp, ignore_errors=True)

    with open(os.path.join(outdir, "manifest.json"), "w") as mf:
        json.dump(manifest, mf, indent=2)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
