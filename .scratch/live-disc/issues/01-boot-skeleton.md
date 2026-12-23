# 01: Bootable DORiS live skeleton

**What to build:** A repeatable live-build entry point that produces a non-installable amd64 DORiS live ISO. It boots in QEMU (BIOS and UEFI) through a custom DORiS boot screen with the welcome blurb, a single entry and a 10-second automatic countdown, then auto-logs in as `doris` with working passwordless sudo. The live boot-proof test entry point verifies this behavior.

Blocked by: none

Status: resolved

- [x] The documented live build validates its Debian build prerequisites and produces a DORiS-named ISO artifact without changing the restoration scripts.
- [x] The built ISO boots under QEMU in both BIOS and UEFI modes to a custom DORiS boot screen showing the welcome blurb and one boot entry, then boots automatically after a 10-second timeout.
- [x] The boot menu exposes no installer, memtest, or fail-safe entries, and the ISO contains no debian-installer artifacts.
- [x] After boot, the session is automatically logged in as user `doris` with passwordless sudo.
- [x] The live static check and the kit self-test pass, and the proof harness asserts those behaviors rather than only capturing screenshots; no restore or per-user setup behavior changes.
