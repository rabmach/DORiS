# 07: Runtime identity and passwordless sudo proof

**What to build:** Extend the QEMU capture/proof harness so the booted image is driven to a runtime shell and proves the live session identity (`doris`), hostname (`DORiS`), and passwordless `sudo` returning `root` from inside the guest. Static squashfs inspection alone is not proof.

Blocked by: 04

Status: resolved

- [x] QEMU capture records a runtime proof screenshot after booting the desktop, using a deterministic guest input path (tty2 auto-login shell or equivalent) and a contract-defined command.
- [x] The proof verifies `USER doris`, `HOST DORiS`, and `SUDO root` from the runtime screenshot, not only from squashfs files.
- [x] Negative controls in `proof-selftest.py` reject wrong runtime identity and failed sudo.
- [x] The proof remains self-contained, leaves no test-only hook in the live image, and passes on the built ISO.
