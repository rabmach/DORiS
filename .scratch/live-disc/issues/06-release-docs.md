# 06: Documented live disc release proof

**What to build:** The live disc is documented and proven as an optional try-it artifact: README instructions explain the live disc, build prerequisites, booting, limits (non-installable, RAM-only), and keep restoration as the primary product; decision journal and bug log record the live-disc decisions and any real bugs found; the static live gate is wired into the kit self-test; a final fresh build passes BIOS and UEFI QEMU proofs and produces the release candidate ISO.

Blocked by: 05

Status: resolved

- [x] README explains what the live disc is, how to build it with documented Debian prerequisites (including python3 and proof-host fonts), how to boot it, and clearly states it is not an installer or a replacement for restoration.
- [x] README documents the full static gate set (static, static-selftest, build-selftest, kit selftest) and the runtime QEMU proof behavior.
- [x] Decision journal entries record the live-disc architecture, build-base decision, boot/identity behavior, and non-goals; bug log entries exist for every real bug found during the work.
- [x] The kit self-test executes live static checks when the live subtree is present, and remains green for a restore-only checkout without requiring QEMU or network.
- [x] A fresh clean build from the repo produces the named release-candidate ISO, and the QEMU BIOS and UEFI boot proofs pass with the final boot screen, auto-login, full DORiS desktop, and hardening checks.
- [x] No restore or per-user setup behavior regresses; the changes remain uncommitted for the maintainer to review and commit.
