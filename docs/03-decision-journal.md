# 03 — The Decision Journal

> *Every line in DORiS was a decision, and most of them hurt. This journal is
> the if/then/buts — why we chose what we chose, what we tried instead, and
> what each choice cost.*

## Quick version

| # | decision | one-line why |
|---|----------|--------------|
| D01 | Openbox/X11, not a DE | lightest keyboard-driven desktop that's still fully custom |
| D02 | Stock Debian kernel, any amd64 | xanmod's edge isn't reachable from the kit; agnostic wins |
| D03 | Firefox + Helium | a hardened daily pair, uBlock built into Helium |
| D04 | Bash + vendored kit, no framework | zero deps, offline, transparent, you can read all of it |
| D05 | Two halves: system vs per-user | one machine, many humans |
| D06 | Idempotent + backup-before-touch | re-runs safe, everything reversible |
| D07 | `$USER`/`$HOSTNAME` tokens, never baked names | hostnames change between installs |
| D08 | Everything vendored, offline | the promise is "one stick, one button" |
| D09 | selftest gates every restore | a broken kit must never run |
| D10 | mkwelcome generates docs from the kit | docs can't rot if the kit writes them |
| D11 | nftables deny-out; outbound TCP all-ports | FTPS passive ports are unknowable until TLS |
| D12 | DNS posture auto-detect | trusted LAN vs direct ISP are different worlds |
| D13 | AppArmor complain-first, then enforce — RETIRED 2026-09-14 | reverted to stock Debian (see D16) |
| D14 | Browser caches on a ramdisk | history never touches disk |
| D15 | powersave governor + `gov` toggle | performance on demand, silence the rest of the time |
| D16 | journald capped + debsecan weekly | small logs, visible CVEs |
| D17 | Interactive browser assistant, not a watcher | the silent watcher died a silent death (D17 = D17's bug) |
| D18 | Watch until installed, don't assume | ClearURLs UUIDs are not what you think |
| D19 | Per-browser markers | one marker hides a half-set-up browser |
| D20 | Split: DORiS (agnostic) + DORiSP53s (profile) | machine specifics are overlays, not core |
| D21 | Remove browser setup and configs from DORiS | users configure their own browsers |
| D22 | VPN UDP stays opt-in in nftables | default-deny stays; commented WireGuard/Tailscale lines make the trade-off visible |
| D23 | scrub catch-all is zero-dep and advisory | warn on unforeseen secret shapes without adding a dependency or false-positive wall |

---

## Platform decisions

### D01 — Openbox/X11 over a full desktop environment

**Decision:** Build the desktop on Openbox + X11, configured by hand
(`config/openbox/rc.xml`), with `tint2`-era extras and no compositor-weight
by default.

**Why:** Full DEs (GNOME/KDE/XFCE) trade a pile of moving parts for
convenience. This machine's ethos is control and silence — a tiled,
keyboard-driven rc.xml gives you 90% of the ergonomics with a fraction of
the surface area. It's the difference between configuring a desktop and
owning it.

**Alternatives considered:** i3/sway (real tiling, but a different muscle
memory and a big paradigm jump for the user); GNOME/KDE (convenient, heavy,
rebellious against the keyboard-first goal).

**Compromise / cost:** No fancy effects, no Wayland path, and the desktop
config is a file you edit — not a settings app. That's the point, but it's a
real cost for a less tinker-y user.

**If-then-but:** If you want Wayland — but, DORiS doesn't configure Wayland;
it warns and stays X11.

### D02 — Stock Debian kernel, any amd64

**Decision:** The agnostic kit uses the stock Debian kernel. No xanmod, no
custom kernels.

**Why:** The live box ran xanmod for a while. Its real edge over stock was
`CONFIG_PREEMPT_LAZY` — which is *compile-time*, unreachable from any sysctl
or kit. That was fine for the trial box, but the kit must restore *any* amd64
machine, and a custom kernel is the least portable, most annoying thing to
vendor. Stock wins.

**Alternatives considered:** xanmod in the kit (rejected — arch-specific
binaries, boot risks, the trial proved the gain wasn't worth it); patched
backports (too fiddly).

**Compromise / cost:** We give up a few percent in latency-tolerance on
`i7-8665U`. Fine. The kit runs everywhere.

### D03 — Two browsers: Firefox + Helium

**Decision:** Ship and configure two — Mozilla Firefox (stock, via Mozilla's
own repo) and Helium (a Chromium fork with uBlock Origin built in).

**Why:** One browser is a single point of failure and a single point of
surveillance. A hardened pair covers the two major rendering engines.
Helium's uBlock built-in means the blocking engine survives extension busts
on that side.

**Alternatives considered:** One browser, hardened (simpler, but engine lock-
in); Brave/Vivaldi forks (proprietary-ish, telemetry questions).

**Compromise / cost:** Helium is a niche Chromium fork — some extensions have
no build for it (see D18), and it needs its own repo, its own key handling,
its own quirks. Worth it.

---

## Architecture decisions

### D04 — Bash + vendored kit, no framework

**Decision:** DORiS is bash scripts plus vendored files, not Ansible, not
Nix, not chezmoi.

**Why:** It must run offline from a stick, on a *fresh* machine that has
nothing installed. Bash is guaranteed present. The whole kit is a few hundred
lines you can read end to end in an hour — the exact opposite of a
declarative framework where the real behavior hides behind layers of
abstraction. Also: it's honest about being a *restore system*, not a config
manager. There's no remote state, no inventory, no cloud to reach.

**Alternatives considered:** Ansible (excellent, but needs a control node and
Python everywhere); Nix (powerful, enormous learning curve, brutal on old
hardware); chezmoi/dotdrop (dotfiles-only, we need system state too).

**Compromise / cost:** Less declarative than the fancy stuff. Idempotency and
rollback are *enforced by convention* in `lib.sh` (see D06), not granted by a
tool. That means discipline — which is why selftest (D09) is a hard gate.

### D05 — Two halves: system vs per-user

**Decision:** `restore.sh` (once, root) and `user-setup.sh` (per user, via
`sudo`/`runuser`).

**Why:** One machine, several humans. Firewall, repos, packages — once.
Dotfiles, browsers, welcome — per person. `user-setup.sh --user bob` restores
bob's world without re-running the machine half or clobbering anyone else.

**Alternatives considered:** One monolithic script (simpler, but every user
gets every previous user's leftovers); a system image (great for identical
machines, useless for humans).

**Compromise / cost:** Some install logic lives in both halves (helpers
shared via `lib.sh`). The seam is real; the separation is worth it.

### D06 — Idempotent + backup-before-touch

**Decision:** Every file write goes through `backup_file`/`backup_and_copy`/
`write_root_file`, which keep a `.bak-opencode`-style original, and every
task is re-runnable without harm.

**Why:** Restores get re-run (first login fails? re-run 10-config). Systems
change. A restore should never destroy evidence of what was there. Reversing
a change = restore the backup, rerun.

**Compromise / cost:** A few hundred KB of `.bak-*` files on first restore.
Worth it — this is the difference between an experiment and a reinstall.

**Scope note (2027-01-01):** System/helper copy paths use these backups; per-user kit files follow the task 10 manifest (D30), and generated/show-once state (welcome.txt, welcome marker, lockd wiring) follows D31 and task 13's check-then-create rules.

### D07 — `$USER` / `$HOSTNAME` tokens, never baked names

**Decision:** Configs ship with `$USER`/`$HOSTNAME` placeholders; `apply_tokens`
bakes them at restore time. `$HOME` is resolved at runtime.

**Why:** The geany config was captured with `bk@debola` hardcoded. Hostnames
change between installs (`debola` → `doris` → ...), users differ. Bake a name
and the kit breaks for everyone else, forever. Tokens cost nothing and fix it
per-user.

**Compromise / cost:** Capturing configs requires scrubbing baked names first
(see `scrub.sh`); occasionally one slips through and 10-config fixes it.

### D08 — Everything vendored, offline

**Decision:** Icons, themes, dotfiles, scripts, hardening configs all live in
the kit. The only online step is `apt` (and the repo adds).

**Why:** The promise is *one stick, one button*. A fresh machine with no
network is still restorable. Also, vendoring pins the config: the kit restores
exactly the version it shipped, not whatever's live today.

**Compromise / cost:** The kit is heavier (icons/themes are real bytes) and
needs discipline to keep current — hence capture/scrub (D09's sibling).

### D09 — selftest gates every restore

**Decision:** `tools/selftest.sh` runs before restore begins (in 00-check).
It parses the package lists, verifies kit files exist, and shell-syntax-checks
every `~/bin` script (by shebang — one script had no shebang, one had
`#! /bin/bash/`). Fail → restore does not start.

**Why:** A broken kit must fail loudly *before* it touches a machine, not
after. The shebang bug, the `grep grep` typo, the divide-by-zero in swap calc
— all caught by selftest before a restore, all real bugs it paid for itself
with. `tools/capture.sh` + `tools/scrub.sh` keep the kit rebuilding itself
from a live box; review the diff, commit.

**Compromise / cost:** A shell-syntax check is not a behavior check. It won't
catch a wrong flag or a wrong file name — but it catches the bulk of kit
decay, and it's free.

### D10 — mkwelcome generates the welcome from the kit

**Decision:** The first-login welcome text is generated by
`tools/mkwelcome.sh` *from the kit itself* — keybinds parsed out of
`rc.xml`, aliases out of `~/.bash_aliases`, timers out of `hardening/`.

**Why:** Hand-written docs rot. The kit changes, the welcome lies, nobody
notices. If the welcome is *derived*, it can't lie.

**Compromise / cost:** The welcome shows real facts, not curated prose — the
format does the thinking.

---

## Security decisions

### D11 — nftables default-deny, outbound TCP all-ports

**Decision:** Firewall is default-deny inbound *and* outbound. Outbound:
loopback, ICMP, DHCP, NTP, plaintext DNS to private ranges only (so any
router's DHCP-pushed DNS works), and **all TCP to any destination**.

**Why the "all-TCP" carve-out:** we *started* with a strict 80/443 host
allowlist. Then came FTPS. The data port is negotiated inside the TLS session
— the firewall can't see it, and allowlisting a high-port range is opening the
door anyway. FTP(S) passive mode is impossible to allowlist from a static
config. Rather than break FTPS, we dropped port filtering for TCP and enforce
trust at the DNS layer instead (NextDNS on the router — filtering works even
though the firewall can't see inside TLS).

**Alternatives considered:** strict allowlist (broken by FTPS); all-open
(no); stateful conntrack FTP helper for plaintext FTP active mode
(loaded — `nf_conntrack_ftp` — but it can't see encrypted PASV).

**Compromise / cost:** Outbound is more open than ideal — any TCP port is
reachable. We accept it because DNS (the last-resort choke point) is
controlled, and inbound stays default-deny. If FTPS ever dies, tighten it
back.

### D12 — DNS posture auto-detect, systemd-resolved removed

**Decision:** `01-connection` detects the network reality: on a trusted LAN
(the router you know, running NextDNS) it pins DNS to the router; on a direct
ISP link it runs `stubby` for encrypted DNS. Home is router-pinned; the
machine on a weird network gets DoT automatically. On the live box,
systemd-resolved was removed outright — router DNS + browser DoH (NextDNS)
replaced it, because RA/DHCPv6-pushed NextDNS IPv6 entries were silently
bypassing the router policy.

**Why:** DNS is the choke point for filtering *and* privacy. But "encrypted
DNS always" is wrong on a trusted LAN — the router's NextDNS filtering is
more valuable than stubby's encryption there. One posture, auto-chosen.

**Alternatives considered:** Always-stubby (breaks router filtering); always-
router (wide open on untrusted links).

**Compromise / cost:** The auto-detect is heuristic (gateway ARP + presence of
a private gateway). It's right in practice; it's documented in the kit.

### D13 — AppArmor complain-first, then enforce

**Decision:** AppArmor ships with profiles in **complain mode** (audit
everything, block nothing), a one-shot reminder timer, and a review workflow
(`aa-logprof`), then `aa-enforce` once the noise is understood.

**Why:** Enforce-without-audit is how you break a working system blind.
Complain-first means every denial is logged before it's enforced — you review
the audit trail, adjust, then flip the switch.

**The footnote that bit us:** on the xanmod kernel the *live* box, AppArmor
wasn't active at all — xanmod's `CONFIG_LSM` omitted it, and the kernel
cmdline had only `root=UUID`. Fix: `lsm=landlock,lockdown,yama,apparmor,bpf`
in `/etc/kernel/cmdline` + `kernel-install add`, regenerating both boot
entries. Stock Debian kernels have AppArmor in LSM by default — the agnostic
kit is fine, but the lesson stands: *verify the security layer is loaded
before you trust it* (that's what `06-verify` checks).

### D14 — Browser caches on a ramdisk

**Decision:** Firefox/Helium cache + history live on a tmpfs (`/dev/shm`),
never on disk.

**Why:** Browsers are the biggest persistent-history leak on a machine. A
reboot wipes it. Cost: a few hundred MB of RAM for a dramatically quieter
disk story.

**Compromise / cost:** Restart the browser = cold cache. Fine — we restart
browsers rarely and the disk silence is the point.

### D15 — powersave governor + `gov` toggle

**Decision:** CPU governor is `powersave` by default, with a one-word toggle
(`gov` → performance, `gov s` → powersave) wired through a systemd service.

**Why:** The machine is a laptop. Most of the time it's idling at 2% — it
should be silent. When it's being pushed, one command flips to performance.
The toggle script preserves the EPP deep-sleep state on the way back.

**Alternatives considered:** `performance` always (hot, loud, wasteful);
`ondemand`/`schedutil` (fine, but the explicit toggle is more predictable).

### D16 — journald capped + debsecan weekly

**Decision:** journald capped at 128M/32M; `debsecan` runs weekly via cron and
pulls CVEs for installed packages.

**Why:** Logs that grow forever are a disk leak nobody notices; CVE awareness
that requires you to remember is CVE awareness that never happens. Capped
logs + a cron CVE scan = small, visible.

**Compromise / cost:** Capped journald loses old logs. Acceptable — that's
what the kernel is for.

---

## DNS posture, revised: stubby retired (2026-09-05)

**Decision:** The direct-mode stubby (DoT to Cloudflare + Quad9 on
127.0.0.1) layer is removed from the kit. A direct/untrusted link now gets
a plain warning — DNS rides DHCP in plaintext — and the honest fix for the
road is browser-level DoH (dns.nextdns.io in Firefox/Chromium) or the
user's own DoT client.

**Why:** The enforcement point for DNS filtering/privacy moved upstream.
The house router runs NextDNS and pushes itself via DHCP option 6; the
router already blocks outbound 853 for LAN clients; every LAN client
(including this kit's own author's box, post-restore) does plaintext DNS
to the router and relies on the router's upstream for the encryption part.
A laptop-side DoT daemon on top of that architecture was dead weight that
no longer matched what machiner's machine actually runs — and the kit
ships what the machine runs.

**Alternatives considered:** Keeping stubby for the "untrusted road"
story (a layer the author's own box no longer runs — the kit would teach
a posture its author doesn't live); switching direct mode to force
public DoH resolvers system-wide (fights captive portals and DHCP-pushed
resolvers — the exact friction the 2026-09-03 DNS-destination-rule removal
taught us).

**Compromise / cost:** On a genuinely untrusted link, system DNS is
plaintext until the user enables browser DoH. Stated plainly in task 01,
task 05, the welcome text, and `06-verify` (which now checks resolv.conf
existence in direct mode instead of a 127.0.0.1 pin). Honest beats
theatrical.

---

## Browser assistant decisions (historical — removed in D21)

> The browser assistant (launched from the welcome, menu-driven) configured
> Firefox + Helium, installed add-ons, and hardened `about:config`. These
> decisions were learned the hard way during the trial installs
> (users `kevin` and `dot`). The entire browser assistant was removed in
> D21 — Firefox and Helium are still installed, but users configure them
> themselves.

### D17 — Interactive assistant, not a silent watcher

**Decision:** The browser setup is an *interactive, menu-driven assistant*
(firefox / helium / both), not a background watcher.

**Why:** The first version was a silent background watcher — and it died a
silent death. Under `set -e`, a `read` from a closed stdin (no TTY) hit EOF
immediately and the watcher exited before doing anything. No error surfaced
until we tried it on `kevin` and the extensions never came. Interactive means
a real TTY, visible feedback, and the user is *there* to click "install."

**Alternatives considered:** fixed background watcher (died on `kevin`);
`policies.json` force-install (rejected — system-wide, hard to remove, feels
like malware to users).

**Compromise / cost:** One click per extension is unavoidable. The user is
shown exactly what to click and the assistant waits.

### D18 — Watch until installed, don't assume

**Decision:** After the user clicks install in the browser, the assistant
*watches the profile dir* for the add-on to appear (as `<id>.xpi`) before
moving on — with a timeout.

**Why:** We originally pre-wired a guessed extension ID for ClearURLs and
treated it as installed. The real build lands under `{74145f27-...}` — not
what we guessed. It "worked" on paper and failed in reality. Watching the
actual profile is the only truthful signal.

**If-then-but:** If the extension never appears within the window, the
assistant says so instead of pretending. The flip side of D17: while Helium's
service is off, web-store fetches silently fail — the assistant warns about
that up front.

### D19 — Per-browser markers

**Decision:** Each browser's setup writes its own marker (and the welcome menu
re-offers whatever's incomplete).

**Why:** A single "browsers done" marker hides a half-set-up browser — done
means *both* browsers are done, and the marker is only written when each one
is actually configured. Per-browser markers + a menu that shows what's left =
no silent gaps.

---

## The split

### D20 — DORiS (agnostic) + DORiSP53s (profile)

**Decision:** The kit was split in two. `~/DORiS` is the machine-agnostic
amd64 restore system (any Debian trixie box: stock kernel, no xanmod/Quadro,
no machine-specific keybinds). `~/DORiSP53s` keeps the original full kit —
the Lenovo P53s specifics (Quadro suspend rules, `bright`/`dim` HDMI-2 keys,
dock layout, P53s wording) — as a profile on top of the same skeleton.

**Why:** The P53s trial taught us everything, but a kit that hardcodes the
P53s is not a restore system for "any amd64 Debian box." Machine specifics
belong in an overlay (per-machine profile), not in the core. Now the core
gets proven on a fresh stock-kernel net-install, and the P53s overlay is
there for when a P53s reinstall happens.

**Alternatives considered:** one kit with conditional blocks (couples the
machines forever); two fully separate kits (drops the shared learning).

**Compromise / cost:** Two repos to keep in sync. But `lib.sh`, task
skeletons, and the welcome machinery are shared — the delta is small
and reviewable.

### D21 — Remove browser setup and configs from DORiS

**Decision:** Strip the entire browser assistant, privacy configs, and
setup menu from DORiS. Firefox and Helium stay in `packages/core.list`
(installed by the system half), but the per-user half no longer configures
them. Users run and configure their browsers at their own leisure.

**Why:** The browser assistant was the most complex, bug-prone piece of
the kit (BUG-006, BUG-008, BUG-010 — three rounds of fixes for a single
feature). It tightly coupled DORiS to specific browser versions, profile
paths, and extension UUIDs. Removing it simplifies the per-user half,
eliminates a class of first-login failures, and lets users configure
browsers the way they want — not the way the kit assumes.

**What was removed:**
- `~/DORiS/browsers/` directory (firefox/helium configs, post-login.sh, install.sh)
- `tasks/user/11-browsers.sh` (the staging task)
- Browser menu from `bin/doris-welcome` and `tools/mkwelcome.sh`
- `BROWSERS_DIR` from `lib.sh`
- All browser references from README, 00-big-picture, 01-the-path
- Selftest checks for browser files

**What was kept:**
- Firefox and Helium in `packages/core.list` (installed by system half)
- `/mnt/ramdisk` tmpfs mount (general-purpose temp cache, not browser-specific)
- `~/browsah` left untouched (user's own repo, not the kit's)
- Decision journal entries D03, D14, D17, D18, D19 (historical record)

**Alternatives considered:** Keep the assistant but make it optional
(keeps the complexity, still breaks on browser updates); replace with a
simpler script (still couples the kit to browser internals).

**Compromise / cost:** Users who want hardened browser configs need to
set them up themselves (or use `~/browsah` directly). The kit no longer
guarantees a specific browser state at first login.

### D15 — Disable the stock cupsd AppArmor profile

**Decision:** `aa-disable cupsd` in task 05. The `cups-daemon` package ships
an AppArmor profile for `/usr/sbin/cupsd` that is fundamentally incomplete.
Rather than maintain our own, we disable it entirely.

**Why:** When AppArmor is active (task 05 enables it via kernel cmdline),
the stock cupsd profile loads in enforce mode and breaks printing completely.
The profile grants `mr` (mmap+read) on `/usr/lib/cups/**` but no execute —
every filter (texttopdf, pdftopdf, pdftops, hpps), every backend (socket,
usb, ipp), every CGI script (admin.cgi, printers.cgi, jobs.cgi), and
ghostscript are denied exec. Fixing that requires:

- Exec rules for filters, backends, CGI, gs (`ix`)
- Capabilities: `setgid`, `setuid`, `fsetid`, `dac_read_search`,
  `kill`, `audit_write` (CUPS drops from root to lp for each filter)
- Read access to fonts (`/etc/fonts/**`, `/usr/share/fonts/**`), fontconfig
  (`/usr/share/fontconfig/**`), poppler CMap data (`/usr/share/poppler/**`),
  ghostscript resources (`/usr/share/ghostscript/**`,
  `/var/lib/ghostscript/**`), ICC profiles (`/usr/share/color/**`)
- PAM abstraction for the web interface authentication
- Explicit `r`/`rw` on directory paths (`/etc/cups/`, `/run/cups/`,
  `/var/spool/cups/`, `/var/cache/cups/`) — `**` glob alone doesn't grant
  directory traversal in AppArmor

Every fix revealed another denial. The profile was 50+ lines of rules and
still incomplete — it's a maintenance tax on every CUPS/ghostscript/poppler
upgrade.

**The math:** CUPS listens on `localhost:631` only. The nftables firewall
already controls all egress. The only risk is a local privilege escalation
via a CUPS filter — which runs as lp, inside a localhost-only service, on a
single-user desktop. The stock profile's cost (broken printing, ongoing
maintenance, surprise breakage on upgrades) far exceeds its benefit.

**Alternatives considered:** Ship a complete cupsd profile (maintenance
burden, always behind upstream); ship in complain mode (noisy audit log,
no real benefit for a localhost service).

**Compromise / cost:** cupsd runs unconfined. Profile file stays on disk
in `/etc/apparmor.d/disable/` — re-enable with `aa-enforce` if the threat
model changes. The disable step is idempotent (checks for existing symlink).

---

*This journal is a living document. When a decision gets overturned, don't
delete the entry — add the new one, and say why the old one was wrong. That
"why" is the entire point.*

## D16 — AppArmor removed from DORiS (2026-09-14)

DORiS's AppArmor layer was two complain-mode profiles (one of which,
`helium-bin`, **breaks Helium when enforced** — D13), auditd to log the
complain denials, a weekly review nag, and stub-pruning code to manage
the ~90 inert stock profiles. Observation only, blocking nothing, with
two bug entries (009, 013) already written against the machinery.

Decision: revert to stock Debian. Debian has AppArmor enabled at boot
since buster; the distro ships what it ships and DORiS adds nothing on
top. The security posture hangs on nftables + DNS strategy + sysctls +
debsecan, which stay. Removed: `hardening/apparmor/`, `hardening/auditd/`,
`apparmor-review-reminder.*` units, `bin/apparmor-review`, the auditd and
apparmor packages from `core.list`, and all tasks/docs references.
Less is more; bug surface smaller; new-user restore one nag quieter.

### D22 — VPN UDP stays opt-in in nftables (2026-12-21)

**Decision:** Keep outbound UDP default-deny. Ship two commented-out rules
in the `output` chain — `#udp dport 51820 accept` for WireGuard clients and
`#udp sport 41641 accept` for Tailscale direct connections — with README
instructions to uncomment, adjust if needed, and restart nftables.

**Why:** A community tester pointed out the silent failure: WireGuard's
handshake to its server's ListenPort (default UDP 51820) is dropped, so it
just sits there with no error; Tailscale can't open direct UDP paths and
falls back to DERP over TCP 443 — it works, just slowly and via a relay.
Leaving the default closed is still right for a default-deny desktop, but
hiding the trade-off costs users a bad night. Commented lines keep the
secure default while making the opt-in obvious right where the rules live.

**Alternatives considered:** Open all outbound UDP by default (rejected —
loses the default-deny posture); open 51820/41641 by default (rejected —
most users don't need them); document it only in the README (helpful, but
the rule belongs next to the chain it edits).

**Compromise / cost:** Users must edit `/etc/nftables.conf` and run
`sudo systemctl restart nftables` (existing boxes need a re-run of task 05
or the same manual edit). WireGuard servers on this box also need the rule
in `input` plus a port forward. Tailscale's source-port rule assumes its
default port: `--port=<n>` needs the number changed, and `--port=0` picks a
random port, so pin it or allow all outbound UDP instead. Replies still
return through `ct state established,related`.

### D23 — scrub catch-all is zero-dep and advisory (2026-12-21)

**Decision:** Add a catch-all heuristic scan to `tools/scrub.sh` for private
key markers and `token=`/`api_key=`/`secret=` assignments anywhere in the
kit. It prints `?? CHECK:` warnings and continues; the known-secret gates
(weather, pianobar, nextdns) still stop the scrub.

**Why:** The explicit gates only cover three spots we already knew about.
Anything new — an SSH key, a token in a script — would sail straight past.
Warnings instead of a hard failure keep heuristic false positives from
blocking a scrub, and plain `grep` keeps the kit zero-dep.

**Alternatives considered:** `gitleaks dir .` (external dependency,
installation and update burden); no catch-all (unseen secrets ship); block
on every hit (a plausible-looking `token=` in docs or code would halt
scrubs).

**Compromise / cost:** Advisory only — it can miss obfuscated or binary
secrets, and a human still has to eyeball each hit. It excludes `.git/`,
`backups/`, `*.log`, `*.bak-*`, and `scrub.sh` itself so old backups and the
scan's own patterns don't self-trip. Existing boxes get it after `git pull`
plus a fresh capture/scrub.

### D24 — Live disc is an isolated optional subtree (2026-12-23)

**Decision:** Build the live disc from `live/` in this repo, using Debian `live-build` targeting trixie amd64 with an `iso-hybrid` image and BIOS syslinux + UEFI GRUB. The normal `restore.sh` / `user-setup.sh` flow stays the primary product; the live builder is an optional artifact that shares the kit's package list, assets, and hardening files.

**Why:** One repo/version avoids drift between the restoration kit and the demo. The live disc exists to let someone boot the real DORiS desktop without installing Debian first; it must not become a second distribution or an installer.

**Alternatives considered:** A separate live-distro repo (rejected: drift and sync burden); a netinst remaster (rejected: installer image, wrong scope); requiring an installed DORiS first (rejected: defeats the try-it purpose).

**Compromise / cost:** Builds need network/apt and live-build host dependencies; the resulting ISO is large (~1.8G) and intentionally ephemeral.

### D25 — Live boot identity and non-installer menu (2026-12-23)

**Decision:** Boot menu has one custom `Boot DORiS Live` entry, the exact welcome blurb, 10-second auto-boot, and no installer/memtest/failsafe choices. Auto-login as `doris` on tty1, hostname `DORiS`, passwordless sudo, and DORiS `~/.profile` starts X on tty1. live-config's own xinit hook is disabled with `nox11autologin` so DORiS owns the desktop startup path.

**Why:** The try-it experience should land in the actual DORiS desktop with the same identity conventions as the kit, and must never look installable. Two competing startx paths would race or hang at a shell.

**Alternatives considered:** live-config's generic xinit autostart (rejected: duplicates/overrides DORiS profile); allowing installer entries (rejected: violates non-installer scope); root auto-login (rejected: wrong identity).

**Compromise / cost:** `doris` has no password and passwordless sudo by design; this is a disposable live session, not a hardened multiuser install.

### D26 — Live hardening is machine-independent only (2026-12-23)

**Decision:** Apply the safe, machine-independent parts of DORiS hardening/tweaks in the live image: default-deny nftables rules, journald caps, DORiS sysctl drop-ins, loginfetch/getty banner, Ctrl+Alt+Backspace, CPU governor service, debsecan cron file, notification autostart, and live welcome wiring. Do not bake host DNS/router pinning, host-specific NetworkManager profiles, or package purges that would break live networking.

**Why:** The live box should carry the DORiS security posture where it is portable, while NetworkManager handles the unknown network it boots onto. Machine-specific posture belongs to the installed restore's task 01/05.

**Alternatives considered:** Run restore task 05 verbatim in chroot (rejected: purges networking/DNS tools and assumes host state); skip hardening entirely (rejected: wrong posture and untruthful welcome); hardcode router DNS (rejected: breaks on other networks).

**Compromise / cost:** Live docs/welcome must not claim installed-system DNS posture or scheduled scans that are not proven; ticket 05 proof checks active hardening and networking at runtime.

### D27 — Live proof drives the booted guest at runtime (2026-12-23)

**Decision:** The QEMU proof OCRs boot screen/desktop and additionally switches to tty2, types a contract-defined command, and asserts runtime identity, passwordless sudo, active nftables/sysctl/journald/loginfetch/notification, and networking from the booted image. Squashfs inspection remains as a payload guard, not a substitute for runtime behavior.

**Why:** Static file presence can pass while login, sudo, firewall, or networking are broken; the proof must fail loudly on runtime regressions and carry negative controls for wrong identity/sudo/hardening.

**Alternatives considered:** Screenshot-only proof (rejected: does not prove identity/sudo/hardening); adding a test-only guest hook/service (rejected: changes the product to test it); keybind injection into Openbox (rejected: flaky in practice; tty2 auto-login shell is deterministic).

**Compromise / cost:** Capture timing is fixed by the proof contract; the proof takes longer (~3 minutes for BIOS+UEFI) and depends on QEMU key injection/OCR.

### D28 — Live DNS fallback, offline timezone guidance, NTP, and theme cron (2026-12-24)

**Decision:** The live image keeps a NetworkManager dispatcher fallback. When DHCP/NetworkManager leaves `/etc/resolv.conf` without a nameserver, it prefers the IPv4 default gateway (router resolver) first, then appends `nameserver 9.9.9.9` as a public secondary. It retries briefly for the default route (dispatcher events can fire before the route appears), marks its own fallback with `# doris-live-dns-fallback` so a later event can upgrade a public-only fallback to the gateway, and never overwrites a DHCP/NetworkManager-supplied nameserver. Timezone stays offline: the live welcome warns that the session starts in UTC and shows a copyable `sudo timedatectl set-timezone America/New_York` remedy (list zones with `timedatectl list-timezones`). Add and enable `systemd-timesyncd` for clock sync and install the existing `doris-theme-flip` user crontab block for the live `doris` user as a demo nicety.

**Why:** Real hardware DHCP did not supply a resolver even though QEMU's SLIRP did; the fallback preserves DHCP DNS when present and guarantees a working demo when absent. Automatic timezone detection would require an external geo-IP lookup, which conflicts with the all-local/no-cloud rule; an honest welcome remedy plus timesyncd keeps the live disc offline-friendly. The theme flip showcases the real DORiS desktop.

**Alternatives considered:** Static `nameserver 9.9.9.9` always (rejected: overrides local/router DNS unnecessarily and fails on LANs that block public DNS); gateway-first fallback with a public secondary (chosen: works on home routers without hardcoding 192.168.1.1); geo-IP API at boot (rejected: cloud/privacy dependency); blacklisting `nouveau` to hide a harmless hybrid-GPU probe message (rejected: breaks pure-NVIDIA machines); build-host timezone (rejected: non-portable).

**Compromise / cost:** Gateway-first fallback still appends public `9.9.9.9` as a secondary, so glibc may use it if the router resolver times out; it is live-only, not installed-system policy. Runtime proof exercises the fallback in the booted guest and asserts the first nameserver equals the default gateway; build-selftest hermetically covers gateway/no-gateway/DHCP/stale-fallback branches. Timezone requires one manual command per live session when not UTC. The theme flip runs at local 16:44/06:34 only if the session is still up then.

### D29 — dumpit pauses for a rewrite; menu labels and Win+Return (2026-12-27)

**Decision:** Remove dumpit from DORiS on 2026-12-27 for a rewrite; it will return. Local copies stay in `~/bin` for now. The `C-S-d` dumpit binding stays in `config/openbox/rc.xml` but is commented out until dumpit returns. Add `W-Return` as an alternate terminal binding beside `W-t`. Relabel the Openbox menu: `Forward` becomes `Time & Date`, `Pianobar` becomes `Pianobar (configure login)`, and `Weather` becomes `Weather (set API key)`.

**Why:** dumpit is mid-rewrite and should not hold the kit selftest or a fresh restore hostage while it is unstable; the commented keybind preserves the intended binding for its return. Win+Return is a familiar alternate terminal chord, while Win+T remains DORiS's own. The labels tell the truth about unconfigured credentials without hiding two best-of-breed apps or leaving dead-click surprises. "Forward" was a private pun; Time & Date says what the date-menu actually is.

**Alternatives considered:** Leaving dumpit in while broken (rejected: red kit selftest/restore friction); deleting the C-S-d binding outright (rejected: comment preserves return path); hiding Weather/Pianobar from the menu (rejected: labels keep them discoverable); moving scripts to `/usr/local/bin` (rejected: DORiS restores per-user `~/bin`); adding an Adwaita theme (declined: Nord/Gruvbox curation and taste).

**Compromise / cost:** Fresh restores have no dumpit until the rewrite returns; Win+T and Win+Return are duplicate terminal bindings in XML; menu labels are slightly longer.

### D30 — Per-user config manifest: skip unchanged, preserve local edits (2027-01-01)

**Decision:** Task 10 tracks every kit file it installs in `~/.config/doris/installed-files.tsv` (home-relative path + installed content hash + mode). On rerun: missing files install; untouched files with unchanged kit copies and modes are skipped with no backup; untouched files whose kit source changed after a pull are backed up and updated (content or mode); user-modified files are left alone (a warning appears when the kit copy also changed; conflict is never resolved automatically). New kit files install; files removed from the kit are left alone and pruned from the manifest. Tokenized config is compared after rendering `$USER`/`$HOSTNAME` through the shared `apply_tokens` helper. Pre-manifest existing files that match the kit are adopted; differing ones are kept as `local:<hash>`, warned once, and never overwritten. Task 12 only supplies a missing `doris-welcome` fallback; task 10's manifest owns all `~/bin` updates. Task 13 does not rewrite `uca.xml` when its lockd actions are already present.

**Why:** A `git pull` followed by `user-setup.sh` previously backed up and recopied every per-user file because `backup_and_copy` was unconditional. That churned backups and could overwrite a user's custom `.bashrc` after a pull. DORiS must be updateable without losing custom digs.

**Alternatives considered:** Keep unconditional restore (rejected: destroys user work after pull); `copy_if_changed` on raw source (rejected: tokenized source always differs from baked destination); skip every existing file forever (rejected: legitimate kit fixes would never reach existing users); delete files removed from kit (rejected: data loss).

**Compromise / cost:** Reruns hash every kit file (cheap at this tree size) and write one manifest when it changes; files that predate the manifest and differ from the kit are preserved as local rather than guessed at. Backups are only created when DORiS actually replaces something. The manifest is written by an EXIT trap so an abnormal exit still saves updates already applied. Backup archives are not created on a genuine no-op run (including when the file-manager handler is already thunar).


### D31 — Welcome shows once, including across pulls (2027-01-01)

**Decision:** `bin/doris-welcome` claims `~/.config/doris/welcome-shown` atomically when it is about to display (before waiting for a keypress or terminal close), in terminal, yad, and plain-stdout paths. Task 12 refreshes `welcome.txt` only when rendered content changed, and once the marker exists it never re-arms or re-shows the welcome on a pull/rerun.

**Why:** The marker used to be touched only after the "press any key" prompt. Closing the terminal or hitting EOF left no marker, so the next login after a pull could show the welcome again; the no-terminal fallback never marked at all; and task 12 re-added a removed autostart line even after the welcome had been shown. Show-once is a promise that must survive `git pull` and reruns.

**Alternatives considered:** Leave marker until dismissal (rejected: replayable); have task 12 create the marker (rejected: skips first show); freeze `welcome.txt` forever (rejected: kit-derived welcome should refresh when content changes); delete marker on pull (rejected: that is the opposite promise).

**Compromise / cost:** If the user closes the welcome immediately after launch it still counts as shown; to see it again they deliberately remove `~/.config/doris/welcome-shown`. The autostart line may remain harmlessly in `autostart`; the script self-exits on the marker.


### D32 — Lockd wiring is verify-once, no notification spam on pulls (2027-01-01)

**Decision:** `tasks/user/13-lockd.sh` stores a `lockd-verified` hash stamp after passing `lockd --selftest` and completing wiring. A pull/rerun with the same `~/bin/lockd` hash exits immediately with no action: no selftest, no update-age fetch, no crontab/mime/Thunar/keybind checks or rewrites, no notification attempts. A changed `~/bin/lockd` re-verifies and rewires once. A legacy pre-stamp install whose wiring is already present records the stamp and exits without action. Managed-age update runs only during that initial verification; internal setup calls suppress display notifications. `bin/lockd --selftest` unsets `DISPLAY`/`WAYLAND_DISPLAY` so its failure-fixture tests never leak real desktop notifications (notification tests set `DISPLAY=:0` explicitly with a stub `notify-send`).

**Why:** Task 13 previously ran the full lockd selftest and online age update on every `user-setup.sh`, including after a pull. The selftest's failure fixtures inherited the live desktop `DISPLAY` and emitted real `notify-send` pop-ups every time; it also made a simple rerun feel like a fresh lockd setup. Pulls should leave already-wired lockd alone.

**Alternatives considered:** Skip task 13 entirely after first run (rejected: missing wiring after user edits would never return; binary changes still need verification); unset DISPLAY only in task 13 (rejected: selftest itself still leaks notifications when run by hand); rely on the weekly cron only (rejected: first-time setup still needs managed age).

**Compromise / cost:** Lockd updates via weekly cron or `lockd --update-age`, not every user-setup; a new `bin/lockd` after a pull triggers one selftest/update-age pass. The state stamp lives at `~/.config/doris/lockd-verified`.
