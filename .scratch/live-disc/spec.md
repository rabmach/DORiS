# DORiS Live Try-It Disc

## Problem Statement

Trying DORiS currently requires installing Debian first (or booting a QEMU VM and walking through the net-installer). A curious user, reviewer, or community tester cannot quickly see the actual DORiS desktop without committing to an installation or build machinery, and screenshots do not convey the keyboard-driven digs, keybinds, tools, and first-login welcome in use.

DORiS must remain a restoration system for a fresh Debian trixie net-install; turning it into another Debian-based distro or supporting an installer is explicitly not the goal. What is missing is a disposable way to boot DORiS itself and look around.

## Solution

Ship an optional, ephemeral DORiS live disc built from the same kit checkout:

- An amd64 Debian trixie live image, booted directly on real hardware or in QEMU, with no installation step.
- A deliberately minimal custom boot screen: DORiS branding, the line "Welcome to DORiS - bespoke digs for your Debian rig", one boot entry, no installer/fail-safe/memtest choices, and a 10-second countdown before automatic boot.
- Automatic login to the full DORiS desktop as the live user `doris`, with all the usual digs: Openbox, panel, wallpaper, keybinds, `~/bin`, configs, welcome screen, and the system hardening/tweaks that make sense on a live box.
- RAM-only state: no persistence, no disk installation, nothing carried over between boots.
- A documented build and proof path in the repo, with static checks and QEMU boot proofs, while the normal restoration flow stays unchanged.

## User Stories

1. As a curious Linux user, I want to boot DORiS without installing Debian or a VM, so that I can try the actual desktop with one USB stick or ISO.
2. As a community tester, I want to download an ISO and boot it on my own amd64 machine, so that I can evaluate DORiS without spending time on the net-installer.
3. As a keyboard-driven desktop user, I want to land in the complete DORiS Openbox environment after boot, so that I can try the real keybinds, panel, aliases, scripts, and workflow.
4. As a visitor using someone else's machine, I want the live session to be RAM-only with no persistence or installer, so that rebooting leaves the host untouched.
5. As a security-minded user, I want the live disc to avoid baking credentials, telemetry, or cloud dependence, and to apply the same sane hardening defaults where live boot allows, so that trying DORiS does not create a soft target.
6. As a reader of the project, I want the boot screen to be simple and calm: a distinct DORiS welcome message, one obvious entry, and a short countdown, so that I do not have to decipher a wall of installer or recovery choices.
7. As a DORiS maintainer, I want the live image to derive its packages and desktop assets from the same restoration kit, so that the live disc and the restoration system do not drift into two products.
8. As a DORiS maintainer, I want the build tooling isolated as an optional artifact builder, so that `restore.sh` and `user-setup.sh` remain the product and the live disc never becomes required to restore a machine.
9. As a DORiS maintainer, I want a repeatable build command with documented Debian build dependencies and a named output artifact, so that producing a new test image is predictable.
10. As a DORiS maintainer, I want automated static gates and QEMU boot proofs for the live image, so that a broken boot or missing desktop fails a check rather than reaching a tester.
11. As a DORiS maintainer, I want the live build to support the same amd64 hardware range as restoration (Intel/AMD microcode, common firmware, graphics drivers, NetworkManager), so that it is not secretly a one-laptop image.
12. As a DORiS maintainer, I want live-session identity to be predictable (`doris`, no password, automatic login, working sudo), so that testers and docs agree on what happens when the desktop appears.
13. As a DORiS maintainer, I want the live image to carry the first-login DORiS welcome and what-it-is documentation, so that the live experience teaches the same thing an installed box does.
14. As a DORiS maintainer, I want the live disc clearly documented as a demo/try-it artifact, not an installer or a new distro, so that the project's scope stays honest.
15. As a DORiS maintainer, I want bugs and decisions discovered while building the live disc recorded in the existing bug log and decision journal, so the reasoning survives future sessions.
16. As a future contributor, I want the live build inputs and boot branding vendored in the repo, so the image can be rebuilt without chasing external assets beyond Debian packages.

## Implementation Decisions

- **Location:** The live builder lives in this repository as an isolated optional subtree (`live/`), keeping one version, one release, and no cross-repo sync for kit assets.
- **Base and tool:** Build with Debian `live-build` targeting trixie amd64, producing an `iso-hybrid` image with BIOS syslinux and UEFI GRUB boot support. A netinst ISO is an installer image, not a live base. Building requires network/apt for Debian packages; the resulting live disc itself works offline.
- **No installer:** Disable and exclude debian-installer and memtest; no install-to-disk entry, packages, or boot menu options. The image is live-only and non-installable by design.
- **Single source of truth:** Live package composition is derived from the restoration kit's core package list plus the same vendor/VA-API additions the restore makes for amd64 hardware. Desktop configs, dotfiles, scripts, icons/themes, wallpapers, and hardening files come from the existing kit directories rather than a parallel copy. Live-specific hooks adapt and tokenize these assets for the fixed live identity.
- **Boot experience:** Vendor a custom GRUB theme and matching syslinux splash using the DORiS abstract wallpaper. Display the welcome blurb "Welcome to DORiS - bespoke digs for your Debian rig" with a single default DORiS boot entry and a 10-second timeout that automatically boots. No extra choices for install, memtest, or fail-safe in the normal menu.
- **Live identity:** Username `doris` (lowercase for login), no password, automatic login on the primary console, automatic X/Openbox start, passwordless sudo as expected by the kit. Hostname is the DORiS brand, `DORiS`, and is not a developer's real hostname.
- **Ephemeral behavior:** RAM-only overlay; no persistence filesystem or persistence boot option; nothing survives reboot.
- **Full digs:** The live environment carries the complete core DORiS package set and desktop experience, including first-login welcome generation and system hardening/tweaks that are meaningful on a live boot. Optional extras remain excluded.
- **Hardening adaptation:** Where a restoration task depends on an installed system or network posture, the live build applies the safe, machine-independent parts at build time and lets live boot/NetworkManager handle runtime network setup; the live image must still leave networking functional on first boot.
- **Artifact and interface:** Provide one documented live build entry point that validates prerequisites, builds the ISO, and writes a clearly named DORiS live ISO into an output directory. Provide a test entry point that runs static live checks and boots a given ISO under QEMU for BIOS and UEFI proof.
- **Selftest integration:** Extend the kit's existing self-test gate with lightweight static checks for the live subtree when present (vendored assets, package-list parity, boot timeout/entry constraints, no installer artifacts), without requiring QEMU or network for a normal restore self-test.
- **Docs and tracker:** Record the formal spec and tickets in the repo's local-markdown tracker; update README, decision journal, and bug log as work lands. No agent commits or pushes; the user commits changes.

## Testing Decisions

- **Good tests:** Verify observable behavior at public seams only: the built ISO boots, shows the expected single-entry boot experience, auto-logs into DORiS, and does not expose an installer; static checks verify kit/live input invariants that are cheap to break. Tests should not assert internal live-build implementation details or specific generated hook script internals.
- **Primary seam:** The built ISO under QEMU, driven by the live boot-proof test entry point. It catches bootloader/theme/timeout regressions, auto-login failures, desktop startup failures, missing DORiS assets, and accidental installer reappearance.
- **Secondary static seam:** The existing kit self-test plus a live static check. It catches package-list drift from the restoration kit, missing vendored branding, wrong boot timeout/entry assumptions, and missing live files before paying the cost of a full image build.
- **Boot-proof behavior:** QEMU runs cover both BIOS and UEFI paths, observe the boot screen/countdown and absence of installer entries, verify the booted identity (`doris`), Openbox desktop/welcome presence, basic DORiS script/config availability, and absence of persistence/installer artifacts. Failure output should include enough serial/screenshot evidence to diagnose red loops.
- **Prior art:** The project already uses shell self-tests and stub/fixture checks for CLI behavior; the live proof extends that pattern with an end-to-end VM boot test rather than mocking live-build internals.

## Review Remediation (ticket 04)

The ticket 04 code review found gaps that must be specified and proven rather than waived:

- **Runtime identity and sudo proof (ticket 07):** The QEMU boot proof must observe the booted session itself, not only static squashfs files. It must prove auto-login identity `doris`, hostname `DORiS`, and passwordless `sudo` returning `root` from inside the booted image, with negative controls that fail on wrong identity or failed sudo.
- **Desktop static gate (ticket 08):** The static live gate must cover the ticket 04 desktop work: required authored assets, overlay generation from kit directories, identity token baking, backup exclusion, executable desktop entry points, and generated welcome/what-it-is outputs, with a negative fixture.
- **Machine-independent live docs (ticket 09):** Live `welcome.txt` and `what-it-is.md` must not bake build-host network posture or claim hardening that is not active in the image. Generation must use explicit live context rather than brittle post-processing of generated text. When hardening lands in ticket 05, the live copy must reflect it truthfully.
- **No developer session state (ticket 10):** Live overlay must exclude developer-specific session/project state (for example Geany's recent-files/session file) rather than merely renaming developer paths to `/home/doris`.
- **Pending system digs and release proof (tickets 05, 06):** Live hardening/tweaks and final release documentation remain required and are tracked by tickets 05 and 06; they are not satisfied by ticket 04. Ticket 05 must prove active hardening and working networking from the booted image, and ticket 06 must deliver the documented, wired, freshly built BIOS+UEFI release proof.

## Quality Baseline

- **Reversible build handling:** Cleanup never destroys arbitrary caller paths or previous ISOs; prior outputs are preserved or quarantined, known build artifacts are cleaned through the build tool where possible, and a stale leftover ISO can never be adopted as the fresh build result.
- **One source of truth:** Committed live inputs are authored files only (bootloader config/branding, custom hooks, package lists). Generated live-build boilerplate is tool output, not committed input; options are not mutated after generation; package ownership is not duplicated; unused cache machinery is removed.
- **Proof must assert behavior:** A boot proof checks boot-screen text, single-entry/no-installer menu, automatic boot timing, login identity, passwordless sudo, and absence of installer/persistence artifacts from the booted image, and is demonstrated to fail on a negative control. Screenshot existence alone is not proof.
- **Live usability guardrails:** A live proof asserts working DNS resolution from DHCP (`/etc/resolv.conf` has a nameserver and name resolution succeeds), desktop alternatives (`x-file-manager` → thunar, `x-text-editor` → sublime_text), the session D-Bus/systemd user manager and `gvfs-udisks2-volume-monitor`/`udisksd` device monitor (with `dbus-user-session` installed; not `thunar-volman`/`gvfs-fuse`, which local proves are unnecessary for visibility). Static/build checks assert the live DNS/NetworkManager config and alternative wiring, with negative controls for each.
- **Live time and demo niceties:** Live docs/welcome state the UTC timezone limitation with a copyable `timedatectl set-timezone` remedy (offline, no geo-IP cloud lookup), `systemd-timesyncd` is present/enabled for clock sync, and the live user gets the same theme-flip crontab schedule as the kit's per-user task when cron is active.
- **Truthful static gate:** Static gates share helpers, report success only when checks pass, syntax-check every authored script, pass the good kit, and fail a deliberately broken fixture.
- **Truthful tracker and docs:** Tracker files follow the documented literal metadata format, reflect real ticket state, and contain no host-local paths or notes; documentation lists complete build and proof prerequisites. Proof-only host tools are documented and stay out of the live image.

## Out of Scope

- An installable DORiS distro, debian-installer integration, or replacing Debian's net-install workflow.
- Persistent live storage, encrypted persistence, or disk-image creation.
- Architectures other than amd64, custom kernels, Wayland desktop configuration, or a second desktop paradigm.
- Adding a cloud build service, telemetry, or non-Debian package sources beyond the kit's existing verified repos.
- Optional extras packages beyond the core DORiS kit.
- Automatically committing, tagging, pushing, or publishing release artifacts from the agent; those remain maintainer actions.

## Further Notes

- A netinst ISO is an installer image, not a live-disc base; the live builder bootstraps a fresh trixie live root through live-build and Debian mirrors.
- Build-host dependencies (`live-build`, `debootstrap`, `xorriso`, `squashfs-tools`, bootloader/EFI packages) and proof-host tools (QEMU/OVMF, screenshot/OCR and ISO inspection tools) are build/proof tools, not DORiS-installed runtime packages, and are documented in the live README.
- The live disc is a presentation/try-it layer; `restore.sh` and `user-setup.sh` remain the only supported way to produce a permanent DORiS machine.
- Formal workflow: local markdown tracker under `.scratch/live-disc/`, one file per ticket, blockers-first; each implementation ticket should be proved independently before moving to the next.
