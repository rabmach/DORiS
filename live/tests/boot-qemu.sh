#!/usr/bin/env bash
# 2026 machiner opencode
# Self-verifying QEMU proof for the DORiS live ISO.
# Boots BIOS + UEFI, captures named screenshots, then asserts the boot blurb,
# single entry, countdown, auto-login doris, sudo root, and no installer or
# persistence artifacts (OCR + ISO/squashfs inspection).
#
# Usage: live/tests/boot-qemu.sh [ISO] [OUTDIR]
# Requires: qemu-system-x86_64, OVMF, ImageMagick convert, tesseract-ocr,
#           xorriso, unsquashfs, genisoimage (isoinfo), python3.
set -euo pipefail

LIVE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ISO="${1:-}"

if [[ -z "$ISO" ]]; then
    shopt -s nullglob
    isos=("$LIVE_DIR"/output/doris-live-*.iso)
    shopt -u nullglob
    if (( ${#isos[@]} == 0 )); then
        echo "boot-qemu: no ISO found in $LIVE_DIR/output (build first or pass a path)" >&2
        exit 1
    fi
    ISO="$(ls -1t "${isos[@]}" | head -1)"
fi
[[ -f "$ISO" ]] || { echo "boot-qemu: ISO not found: $ISO" >&2; exit 1; }

for cmd in python3 qemu-system-x86_64 convert tesseract isoinfo xorriso unsquashfs; do
    command -v "$cmd" >/dev/null || { echo "boot-qemu: missing required tool: $cmd" >&2; exit 1; }
done
[[ -f /usr/share/OVMF/OVMF_CODE_4M.fd && -f /usr/share/OVMF/OVMF_VARS_4M.fd ]] || {
    echo "boot-qemu: OVMF firmware not installed" >&2
    exit 1
}

OUT_ROOT="${2:-${TMPDIR:-/tmp}/doris-live-proof}"
mkdir -p "$OUT_ROOT"
OUT="$(mktemp -d "$OUT_ROOT/run-XXXXXX")"

for mode in bios uefi; do
    echo "== $mode boot capture =="
    python3 "$LIVE_DIR/tests/qemu-capture.py" \
        --iso "$ISO" --mode "$mode" --outdir "$OUT/$mode"
done

echo "== verifying boot proof =="
python3 "$LIVE_DIR/tests/proof-check.py" --iso "$ISO" --outdir "$OUT"
echo "boot-qemu: proof artifacts in $OUT"
