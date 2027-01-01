# DORiS — Debian Openbox Restoration Script

DORiS is a Debian Openbox restoration script and opinionated desktop kit: run it after a fresh Debian 13 (trixie) net-install and it restores a complete, hardened, keyboard-driven Openbox desktop — themes, keybinds, scripts, apps, welcome, and docs included. It's elegant and unobtrusive - easy to get there and easy to use; run the 'restoration' script and enjoy.

### It's always best to clone DORiS and not rely on the live disc being the most up to date; also, DORiS is definitely a 'restoration' system and not at all a 'distribution'

> **Releases:** current is **v2.5 — DORiS Live**. Older kit release tags were pruned to keep the repo tight; new live disc, as well. Past cloners can still pull updates.

DORiS is a desktop restoration/installation system for **any amd64 machine** running Debian. It was initially a handy way for me to restore my own setup after a net-install, and it still is, but, being machine agnostic makes it a cool thing to share. Run it after a fresh net-install and there you go, sets up a performant Debian and Openbox general purpose desktop — keyboard-driven, hardened — from one kit. Everything the restore needs is vendored inside this repo, so it works offline: the system half needs `apt`, and per-user lockd setup additionally tries a verified upstream-age fetch (falling back to system age offline). I have been running the <a target="_blank" href="https://github.com/tycho-kirchner/fastcompmgr" title="fastcompmgr">fastcompmgr</a> compositor for some years and it's been great so it's included in DORiS run from ~/bin.

I used to insist that DORiS was for experienced users that wanted to 'restore & go', and it still is. It's also for a new user to the Linux (Debian, obviously) that doesn't want to have any struggle because it's a long running desktop paradigm that simply works, as in, there's really nothing to configure, no struggle. You can, of course, play around and go the DE route with that set of niceties and frustrations, or run through the plethora of other WM (window managers), nobody is stopping you at all and sometimes that's a pretty cool journey. It's a simple and light desktop as well that is eminently scalable landing you with 1500 packages that have you working/playing from the get go. I cannot stress enough that DORiS is keyboard driven - see the handykeys.odt file in your /home/$USER directory, or read the welcome message after logging in.

![DORiS Debian Openbox desktop with Gruvbox theme](docs/images/doris1.jpg)
*DORiS desktop — Openbox, keyboard-driven, tuned. Included themes are Gruvbox-dark (evening) 🠭 and Nordic master (daytime) 🠳, gnome apps cooperate; it's all good. In fact, hit c'tarl+shift+t one time. Actual DORiS wallpapers are The Birth of Venus and a painting by Grimshaw (depicted above) - Palaver shown below in Nordic is certainly included*

![DORiS Nordic Openbox desktop](docs/images/desktop.jpg)


### DORiS screenshots from 29 dec 26

![DORiS updated everyday Openbox menu](docs/images/menu-and.jpg)
*Updated menu - direct to handy apps and minus my weirdness - Flammarion (crop'd) wallpaper added to Pictures/backgrounds*


![DORiS Thunar right-click custom actions](docs/images/right-click.jpg)
*Some right-click action in Thunar, uca.xml is custom in DORiS and includes additional Nautilus Scripts*


## Try it without installing: the optional live disc

DORiS also has an optional ephemeral **live try-it disc** built from the same kit: boot it on amd64 hardware or in QEMU, land in the real DORiS Openbox desktop as `doris` (auto-login, passwordless sudo), look around, and reboot — nothing persists. You can, however, make some changes that will be saved after logging out and back in, for example, setting up an external monitor. It is **not** an installer and never replaces `restore.sh` / `user-setup.sh` as the way to build a permanent DORiS machine.

[Grab it](https://github.com/rabmach/DORiS/releases/download/v2.5/DORiS-Digs-Live.iso), burn it, boot and go.

```sh
sudo ./live/build.sh --clean     # needs network/apt; output: live/output/doris-live-trixie-YYYYMMDD.iso
sudo ./live/build.sh --clean --name DORiS-Live-mybuild   # custom output name: live/output/DORiS-Live-mybuild.iso
# boot the ISO in QEMU/BIOS+UEFI, or write it to a USB stick:
#   sudo dd if=live/output/doris-live-trixie-YYYYMMDD.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

The live disc carries the full core package set and DORiS desktop, machine-independent hardening/tweaks (default-deny nftables, journald caps, DORiS sysctls, loginfetch, notification autostart), first-login welcome, and `~/what-it-is.md`. When the `live/` subtree is present, `tools/selftest.sh` runs the live static checks too; a restore-only checkout stays green without them.

[**Get there from here.**](docs/01-the-path.md)

Install Debian with the net-installer, probably easiest to use advanced, expert install (text). Enable a root account (give root a password) and when it's time to install software, uncheck everything but standard system tools - DORiS is a custom box; built, like you want.

## Debian Openbox restoration: install flow

**the prep**
```sh
  log in as root
  install: git aptitude sudo
  run visudo to add my user like: $USER ALL=(ALL:ALL) NOPASSWD:ALL
  log out of root
  log into user account
```
**grab DORiS and install**
```sh
  git clone https://github.com/rabmach/DORiS
  cd DORiS/
  sudo ./restore.sh
  go have a smoke
  ./user-setup.sh
  sudo systemctl reboot
```

First-login welcome screen greets you with keybinds and whatnot. DORiS also creates a handy what-it-is doc for every new user on the box. It's called, *clears throat*, what-it-is.md and lives in ~/

Vendor firmware (Intel/AMD microcode, VA-API drivers) is auto-detected at install time, and hardware-specific extras are optional overlays that never touch the core kit. Wifi works out of the box on the common laptop cards — NetworkManager is installed and handles it, firmware for Intel/Realtek/Atheros/Broadcom/MediaTek is in the core list, and joining a network is `nmtui` in any terminal (or the panel applet).


## The kit layout

```
DORiS/
├── restore.sh            system runner (root)
├── user-setup.sh         per-user runner
├── lib.sh                shared library (network/dns/backup/token helpers)
├── packages/             core.list + extras.list
├── tasks/
│   ├── system/           00-check … 06-verify
│   └── user/             10-config, 12-welcome
├── config/               ~/.config (tokenized with $USER / $HOSTNAME)
├── home/                 dotfiles + films.txt
├── bin/                  ~/bin scripts (incl. doris-welcome)
├── local/share/          icons, themes, fonts, Thunar scripts (→ /usr/share)
├── Pictures/backgrounds/ wallpapers
├── hardening/            nftables, journald, udev, systemd, cron, sysctl.d, loginfetch
└── tools/                selftest.sh, runtime-selftest.sh, user-restore-selftest.sh, mkwelcome.sh, capture.sh, scrub.sh
```

`$USER` and `$HOSTNAME` are baked into config files at restore time; executables
resolve `$HOME` in config files at runtime, so the kit ships no hardcoded usernames or hostnames
(hostnames change between installs — they're tokenized, not captured).
`tools/selftest.sh` checks that before every restore (and you can run it by hand);
`tools/runtime-selftest.sh` proves dry-run (user/root), `--only`/`--skip`/`--ask`,
second-user targeting, backup roundtrip (file/dotfile/directory), failure
injection (network/apt/stop codes), DNS fallback, lockd cron/Thunar/mime-cache
idempotence, and `gendoc` in a throwaway kit and HOME.
`tools/user-restore-selftest.sh` proves task 10's per-file manifest: no-op
reruns, kit content/mode updates with backups, local edit preservation (content
and mode), new bin files alone, removed files left alone, task 12 not clobbering
`~/bin/doris-welcome`, welcome text unchanged when identical, and the real
`doris-welcome` marking itself shown before dismissal and never re-showing after
a pull refresh.


**DORiS is split into two halves:**

| half | script | when | does what |
|------|--------|------|-----------|
| **system** | `sudo ./restore.sh` | once per machine | repos, packages, system-wide icons+themes, firewall, DNS strategy, logs, timers |
| **per-user** | `./user-setup.sh` | once per user | dotfiles, `~/bin`, films.txt, wallpapers, first-login welcome |

Run the system half once, then the per-user half for every user who logs
in on that machine. Both are safe to re-run and back up before overwriting:
system tasks skip what is already done; task 10 tracks installed files in
`~/.config/doris/installed-files.tsv`, skips unchanged files, updates kit
changes after backup, and leaves user-edited files alone (warning when a kit
change collides with a local edit); task 12 refreshes the welcome text only
when it changed and never re-arms or re-shows the welcome once its
`~/.config/doris/welcome-shown` marker exists.

## Options

```
sudo ./restore.sh                # full system restore
sudo ./restore.sh --list         # show system tasks
sudo ./restore.sh --only 03      # run just one task
sudo ./restore.sh --skip 05      # skip a task (repeatable)
sudo ./restore.sh --dry-run      # print what would run
sudo ./restore.sh --ask          # confirm each task
sudo ./restore.sh --extras       # also install packages/extras.list

./user-setup.sh                  # set up the invoking user
sudo ./user-setup.sh --user bob  # set up another user
./user-setup.sh --list           # show per-user tasks
./user-setup.sh --dry-run        # print what would run
```

Env vars: `DORIS_ASK=1`, `DORIS_EXTRAS=1`, `DNS_SERVER=…`.


## What the system half restores

| task | what |
|------|------|
| 00-check | root, amd64, **networking (dies without it)**, Wayland detection (warns, stays X11), kit self-test |
| 01-connection | **auto-detects** trusted-LAN vs direct-ISP and picks the DNS strategy (see Security) |
| 02-repos | apt repos: Mozilla (Firefox), Helium, Sublime Text; key fingerprints verified |
| 03-packages | full core package list (see `packages/core.list`) + stock kernel + vendor microcode (auto-detected) + optional extras |
| 04-assets | **icons + themes + Hack fonts → `/usr/share`** so root apps match; icon caches rebuilt; nothing in `~/.local` |
| 05-hardening | nftables, DNS (router pin; direct links get a plain warning), journald caps, debsecan cron, ramdisk tmpfs, CPU governor, sysctl drop-ins (`hardening/sysctl.d/60-doris-*.conf`) |
| 05-tweaks | loginfetch tty banner (dynamic `/etc/issue` on every tty login), C'tarl+Alt+Backspace kill-X, boot to multi-user + tty1 autostart X |
| 06-verify | confirms the important bits took, writes the install marker |

## What the per-user half restores

| task | what |
|------|------|
| 10-config | `config/` → `~/.config`, `bin/` → `~/bin`, `home/` → `~/` (dotfiles + **films.txt**), Thunar scripts, `Pictures/`; `$USER`/`$HOSTNAME` tokens baked in; per-file manifest skips unchanged files, backs up/updates untouched kit changes, and never overwrites user-edited files; the timezone is *not* baked — `.bashrc` reads the box's own `/etc/timezone` (or `localtime`) at shell start, so any coast works |
| 12-welcome | generates the first-login welcome from the kit (keybinds, aliases, timers, admin apps, credential nags, dad joke); refreshes `welcome.txt` only when changed and never re-arms/re-shows it after the show-once marker exists |
| 13-lockd | wires **lockd** (v1.2) — one-word encryption (age underneath): Thunar right-click family, `*.age` double-click unlock, Apps-menu launcher, **C'tarl+Alt+E** quick-lock. Originals wiped after byte-verification (`--keep` opts out); your key is born on your first run, backed-up at ~/Desktop. Legacy keys get a calm path to a new post-quantum key (`--replace-legacy-key`, `--reencrypt`), one-off passphrases get an encrypted Desktop receipt backup, and weekly **Monday/Thursday 09:00 local** age-update checks are added as an idempotent user crontab marker block. Once verified and wired for that lockd script hash, reruns exit with no lockd action (no selftest, update-age fetch, cron/mime/desktop rewiring, or notification pop-ups); a changed `bin/lockd` re-verifies once |


## Applying updates

`git pull` only downloads the new scripts — it changes nothing on your box.
To apply a kit update, re-run the half that owns the changed task:

* system-level changes (`tasks/system/*`, e.g. `update-alternatives`,
  nftables, sysctl, packages) → `sudo ./restore.sh`

* user-level changes (`tasks/user/*`, `config/`, `bin/`) →
  `./user-setup.sh`

Backups go to `<kit>/backups/` first, already-done system steps are skipped,
task 10 skips unchanged user files and preserves local edits, and nothing is
re-downloaded. If in doubt, run the
system half too — it re-verifies what matters (task 06) rather than
wrecking anything.

## Security (Safety, really)

Two postures, decided automatically at runtime:

* **Behind a router** (default gateway is RFC1918/link-local/ULA): that
  router is trusted — DNS is pinned to it (default `192.168.1.1`, override
  with `DNS_SERVER=…`). Guest wifi profiles are skipped.
* **Straight into the ISP's router** (public/CGNAT gateway): the link is
  *not trusted*. DORiS says so plainly: DNS rides DHCP (plaintext) there.
  For encrypted DNS on the road, use browser-level DoH (e.g.
  `dns.nextdns.io` in Firefox/Chromium) or your own DoT client — the old
  stubby (laptop-side DoT daemon) layer is retired.
* Unknown → treated as untrusted. If it misdetects, set it by hand:
  `echo router > /etc/doris/mode` and rerun task 05.

The rest, regardless of posture:

* **nftables**: default-deny inbound *and* outbound. Outbound allows
  loopback, ICMP, DHCP, NTP, DNS (family-agnostic), mDNS, and all TCP
  (FTPS/FTP passive data channels need an arbitrary port revealed inside
  TLS). `nf_conntrack_ftp` covers FTP active mode. Inbound stays
  default-deny. Outbound UDP is default-deny too, which catches VPNs:
  WireGuard (to a server on the default UDP 51820) stays silent, and
  Tailscale direct connections (it sends from UDP source port 41641 by
  default; if you set `--port`, match that instead) fall back to a slow
  DERP relay over TCP 443 — uncomment the matching line in
  `/etc/nftables.conf` and run `sudo systemctl restart nftables`.
* **AppArmor**: reverted back to stock Debian default, the security
  posture hangs on nftables + DNS + sysctls + debsecan.
* **journald** capped (64M/16M rotate, 1 month retention), **debsecan**
  weekly CVE scan cron.
* **CPU governor powersave** by default (`~/bin/gov` toggles performance).
* **/mnt/ramdisk** tmpfs — general-purpose temp cache.

Everything is reversible; originals back up to `<kit>/backups/` before
changes (`cp -a` copies, nothing is deleted until you are happy).

## Welcome screen

The first-login welcome is generated from the kit itself
(`tools/mkwelcome.sh`): keybinds come out of `config/openbox/rc.xml`,
aliases out of `home/.bash_aliases`, timers out of `hardening/`. Add a
keybind or alias, re-run `./user-setup.sh`, and the welcome text updates
only if its rendered content changed. The screen itself shows **once**:
the marker `~/.config/doris/welcome-shown` is claimed when the welcome is
about to display, so pulls and reruns never show it again. Delete that
marker only if you deliberately want to see it again. It also lists the
one-time credential chores that **you may ignore completely**:

* **pianobar** — your PANDORA account in `~/.config/pianobar/config`
  (uncomment `password_command`).
* **weather** — your OpenWeatherMap key in `~/.config/weather_sh.rc`.
* **keepassxc**,
  **claws-mail** accounts, **filezilla** sites.
* **`~/bin/nbp`** needs a gpg secret key set as your default (nbp encrypts to
  your default secret key automatically — no key name hardcoded anymore).


## Theme flip

**C'tarl+Shift+T** (or right-click menu → "Theme")
flips the whole desk between **gruvbox and nord** in one shot with a small
confirm: GTK3 + GTK4 themes, the Openbox window theme, geany's colorscheme,
alacritty, mc's skin, btop's theme, the wallpaper (gruvbox wears the
painting, nord wears palaver), and even the GTK2 include — dressing the
logout dialog and the panel too. Already-open apps pick it up for new
windows; geany repaints on restart, and mc/btop likewise take the new suit
the next time you open them. One habit to know: close mc *before* flipping —
when mc quits it rewrites its own config, so an mc born in the old theme
will paint the old skin back when it exits. **C'tarl+Shift+n** flips right to nord
and **C'tarl+Shift+g** flips to gruvbox, both immediate and no confirmation.

The tool is `~/bin/doris-theme` — it reads the current theme back out of your
config (no state file to go stale) and backs up every file it touches as
`*.bak-doris-theme`. `--selftest` reports what's present; `--flip-to nord`
flips without the popup. Both theme sets ship in the kit, so the flip works
on a fresh install before you've touched anything. Also, I have included a crontab to
automagically switch themes based on time; it's very cool. Maybe run crontab -e and
change the times if your not America/New_York (EST)

## lockd

 One-word and very handy file/directory encryption, right-click to keybind. On by default: it's a *function*, not a taste. Standalone repo: [rabmach/lockd](https://github.com/rabmach/lockd) (DORiS embeds a snapshot of lockd v1.2; the repo is upstream-of-record).

Vendored lockd v1.2 adds:

- **Managed upstream age with safe fallback**: task 13 fetches and installs the latest verified upstream age at user level by default (offline/failure warns and leaves system age active). `lockd --check-age` reports managed/system/effective/latest versions; `lockd --update-age` verifies GitHub's SHA-256 digest, sanity-checks the binaries, then switches atomically and keeps the previous two versions. Never uses sudo and never touches `/usr/bin/age`; logs rotate under `~/.local/state/lockd/`. Task 13 also installs the twice-weekly user crontab marker block (Monday + Thursday 09:00 local, `LOCKD_SCHEDULED=1`, desktop display context) so the update offer shows up in the desktop session when a newer upstream age exists.
- **Legacy-key path forward**: the notice says nothing is wrong and existing files still work, then names `lockd --replace-legacy-key` (auto-updates age if needed, creates a new post-quantum key, keeps the old encrypted key archived as a decrypt-only fallback) and `lockd --reencrypt file.age` (decrypt with current/archived keys, verify with the new key alone, atomically replace; failures leave originals untouched).
- **Encrypted Desktop backup of one-off passphrases**: `lockd --pass` shows and files the generated passphrase, and when your lockd key exists writes a dated `lockd-oneoff-*.age` receipt backup on the Desktop encrypted to your key's public key. No key/Desktop yet: the one-off still succeeds with a clear skip message.
- **Calm failure handling**: failed checks and failed updates log, print, and notify with reason, proposed remedy, and active-age reassurance; missing tools like `curl` say to install them; successful **Update now** confirms once.


## Rebuilding the kit from a live box

```sh
cd ~/DORiS && tools/capture.sh && tools/scrub.sh
```

`capture.sh` re-vendors `~/.config`, `~/bin`, `~/.local`, `~/Pictures`,
`~/home` dotfiles and the `/etc` hardening files. `scrub.sh` walks the
result and strips usernames and runtime junk - and stops you cold if a
real key (weather, pianobar, nextdns) is still in there. A catch-all
advisory scan also warns about private keys or token=/api_key=/secret=
assignments anywhere else in the kit. Review the diff before committing.

## Try it in a VM

Try DORiS real quick on a disposable QEMU guest and
watch the kit work end to end.

1. Grab the [Debian trixie netinst ISO](https://www.debian.org/distrib/netinst).
2. Create a disk and boot the installer with KVM:

   ```sh
   qemu-img create -f qcow2 doris-test.qcow2 20G
   qemu-system-x86_64 -enable-kvm -m 4096 -cpu host \
     -cdrom debian-trixie-netinst.iso \
     -hda doris-test.qcow2 \
     -netdev user,id=n0 -device e1000,netdev=n0 -boot d
   ```

   No KVM? Swap `-enable-kvm -cpu host` for `-accel tcg` — slower, works anywhere.

3. Net-install as normal: a root password, your user added to sudo, "standard
   system utilities" only. Reboot — this time boot the disk (`-boot c`, no
   `-cdrom`).
4. As your new user:

   ```sh
   sudo apt-get install -y git
   git clone https://github.com/rabmach/DORiS ~/DORiS
   cd ~/DORiS
   sudo ./restore.sh     # system half
   ./user-setup.sh       # per-user half
   ```

5. `startx` and meet your new desktop. QEMU's user-network gateway (`10.0.2.2`)
   counts as a trusted LAN, so the kit picks the router DNS posture
   automatically.

## FAQ

**Is DORiS a Linux distribution?** No. DORiS is a restoration system for a fresh Debian 13 (trixie) net-install, not an installer or a distro.

**What is the fastest way to try DORiS?** Grab the optional live disc from [Releases](https://github.com/rabmach/DORiS/releases), burn/boot it, look around, and reboot — nothing persists.

**How do I restore the Debian Openbox desktop?** Run `sudo ./restore.sh` on a fresh Debian trixie net-install, then `./user-setup.sh` as your user.

## Credits and vendored pieces

- **Extreme Ultimate .bashrc** by Jeff Guy (jeffguy) — SourceForge
  <https://sourceforge.net/projects/ultimate-bashrc/> (0BSD). The directory
  alias array, `lll` helper, and several `.bash_functions` helpers
  (`hascommand`, `findtext`, …) are adapted from it.
- **Kora icon theme** by bikass — GPL-3.0, refreshed from upstream master
  (`https://github.com/bikass/kora`); upstream `LICENSE` and `README.md` are
  included under `local/share/icons/kora/`.
- **BunsenLabs bunsen-pipemenus** — GPL-3.0. `bin/places-pipemenu` is adapted
  from `bl-places-pipemenu` (John Crawley); `bin/recent.py` is a Python-stdlib
  port of `bl-recent-files-pipemenu` (Jens John) so no Lua packages are needed.
- Other vendored pieces include **fastcompmgr** (tycho-kirchner), **Nordic**
  (EliverLara), **Nord-Openbox-theme** (the-zero885), **Hack Nerd Font**
  (Nerd Fonts), and **weather.sh** / **forecast.sh** (uriel1998).

## The docs, related

* [**00 — The Big Picture**](docs/00-big-picture.md) — quick version first,
  then the architecture exploded: the two halves, the restore flow, task by
  task, the supporting machinery, and the honest limits.
* [**01 — The Path**](docs/01-the-path.md) — what you need, the concepts,
  and the step-by-step from fresh net-install to running DORiS.
* [**02 - ethos/creed**](docs/02-creed.md) - Because, why? 
* [**03 — The Decision Journal**](docs/03-decision-journal.md) — every real
   decision in the kit, with the if/then/buts: why Openbox, why bash, why the
   firewall has an all-TCP outbound, why the kit split in two.
* [**04 — The Bug Log**](docs/04-bug-log.md) — the bugs that survived to a
  real machine: fresh-install ownership, the invisible task failure, the
    stale key pin. Each with root cause and fix, kept as a teaching record.

---

Why did the doris restore script break up with the live distro?
Because it was too easy to `boot`!

`startx`, and press all the keys. Later, bitches!
