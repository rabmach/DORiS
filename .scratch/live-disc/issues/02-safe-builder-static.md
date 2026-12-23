# 02: Safe single-source builder and truthful static gate

**What to build:** The live build works from one authoritative source of authored inputs and handles cleanup, failures, outputs, and branding safely and reversibly. The static gate is trustworthy: shared checks, complete script syntax coverage, and no success message when a check failed. The complete build prerequisites and corrected boot blurb/theme are documented and verified.

Blocked by: 01

Status: resolved

- [x] Build cleanup and output handling are reversible: no destructive deletion of arbitrary caller paths or previous ISOs; prior outputs are preserved/quarantined; a stale leftover ISO can never be adopted as the fresh build result.
- [x] Live-build has one source of truth: only authored inputs are committed (bootloader config/branding, custom hook, package list); generated boilerplate is build output, no post-generation sed mutation or duplicate package ownership, and dead/unused cache machinery is removed.
- [x] Failure messages for missing prerequisites, non-root invocation, and missing output are accurate and actionable; help does not depend on a brittle line range; authored scripts carry the repo attribution header.
- [x] Boot blurb matches the spec text exactly and the GRUB theme property typo is fixed.
- [x] The static gate uses shared helpers, reports package success only when all required packages are present, syntax-checks every authored shell/Python/hook script, passes the good kit, and fails a deliberately broken fixture.
- [x] README lists the complete build prerequisites, and the kit self-test remains green.
