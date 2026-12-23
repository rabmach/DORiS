# 03: Self-verifying QEMU proof harness

**What to build:** The QEMU proof harness actually verifies behavior from the booted image instead of only checking that screenshots exist. It asserts the boot-screen blurb and single-entry/no-installer menu, auto-login as `doris`, passwordless sudo returning `root`, and absence of installer/persistence artifacts; it fails when any of those are wrong. Capture mechanics are fixed and the proof host prerequisites are documented.

Blocked by: 02

Status: resolved

- [x] The proof harness asserts the real boot experience from BIOS and UEFI runs: welcome blurb, single DORiS entry, 10-second automatic boot, and no installer/memtest/failsafe entries.
- [x] The proof harness asserts auto-login identity `doris`, passwordless sudo output `root`, and absence of installer/persistence artifacts from the booted image; it fails on a negative control.
- [x] QEMU capture mechanics are correct: shifted characters such as `_`, collision-free timestamp filenames, closed handles, KVM detection with TCG fallback, CPU/SMP options, `python3` preflight, friendly missing-ISO failure, and one shared timing/filename contract between capture and proof scripts.
- [x] The proof output directory is safe and portable (no `rm -rf` on a caller-supplied directory, no machine-specific default path), and proof-only host tools including OCR are documented in README rather than installed in the live image.
- [x] The static gate and kit self-test remain green.
