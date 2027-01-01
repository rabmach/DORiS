# 04 — The Bug Log

> *Every bug that survives to a real machine gets an entry here: the symptom,
> the root cause, and the fix. Not deleted when fixed — the "why" is the whole
> point, and a fresh net-install is the only test that counts.*

## Quick version

| bug | symptom | root cause | status |
|-----|---------|------------|--------|
| **001** | user-setup: `mkdir: Permission denied` all over a fresh install; thunar/win+f tweak silently missing | home ownership settled only at end-of-task; run-as-user steps ran too early | fixed |
| **002** | system half: `05-tweaks FAILED (exit 1)`, loginfetch banner never installed | undefined `$HARDENING` → `set -u` abort | fixed |
| **003** | failing tasks left no trace in the log | `run_tasks` never captured task output | fixed |
| **004** | every fresh restore: "Mozilla key fingerprint MISMATCH" | kit pinned an outdated Mozilla key fingerprint | fixed |
| **005** | plain `./user-setup.sh`: "Permission denied" flood | kit logs + backups/ left root-owned by the sudo system half | fixed |
| **006** | welcome skipped straight into the browser menu | stale key in the tty queue answered "press any key" (or empty welcome.txt skipped the gate) | fixed |
| **007** | win+f never opened thunar, silently | the per-user half called `sudo update-alternatives` (needs a password on fresh installs) | fixed |
| **008** | browser assistant: "profile detected" before any first-run happened | `profiles.ini` is written at browser spawn, so the wait loop matched it immediately | fixed |
| **009** | fresh restore: `auditd failed to start`, 06-verify "auditd is active" FAILED | `write_root_file` used `cp -a`, which preserved the git-checkout *owner* onto `/etc` files → auditd refuses non-root-owned config; `loginfetch` became a root-run binary owned by the checkout user (privesc smell) | fixed |
| **010** | fresh-profile browser setup hung: Firefox launched, first-run done, browser closed, assistant never continued | Debian's `firefox` is a launcher ELF that `execv()`s `firefox-bin`; the watcher's `pgrep -x firefox` can never match, so the profile was never accepted and the loop ran its full 20-min timeout | fixed |

---

## BUG-001 — user-setup home ownership: `mkdir: Permission denied` everywhere

**Symptom (reported from a fresh net-install, 2026-08-13, the 8440):**
`user-setup.sh` spewed `mkdir: cannot create directory … Permission denied`
errors across the run. A manual `sudo chown -R machiner:machiner /home/machiner`
was required before a re-run would work. And after that successful re-run, the
`win+f` → thunar **x-file-manager tweak was still not done** — with an error
message that never surfaced during the restore.

**Root cause (two layers):**
1. `user-setup.sh` performs file operations as the runner's UID. Invoked via
   `sudo`, everything it copies into `$CURRENT_HOME` lands **root-owned**, and
   ownership was only corrected by `own_as_user` at the **end** of each task.
2. In `10-config.sh`, the run-as-user step
   (`runuser -u "$CURRENT_USER" -- xdg-mime default thunar.desktop inode/directory`)
   executes **before** that end-of-task chown — so it wrote into a root-owned
   `~/.config` and failed. The failure was then swallowed by
   `2>/dev/null || true`, so the tweak silently never applied.
   Invoked as the plain user against a root-owned home, the same ordering made
   every `ensure_dir`/`mkdir` fail.

**Fix:**
- New `settle_ownership()` in `lib.sh` — when running as root, `chown -R
  $CURRENT_HOME` to `$CURRENT_USER` **at the very start of `user-setup.sh`**,
  before any task runs. This mirrors the manual chown that fixed the machine,
  and makes run-as-user steps work regardless of how the runner was invoked
  (or what a previous run left behind).
- `10-config.sh` now logs file-manager step failures instead of swallowing
  them (`warn` + a re-run hint), so a future regression is visible.

**Cost / note:** a whole-home `chown -R` at the start of a sudo-run is cheap
(ownership only, no data) and only ever touches the target user's own home.

---

## BUG-002 — `05-tweaks.sh`: unbound variable `$HARDENING`

**Symptom:** `TASK 05-tweaks FAILED (exit 1)` during the system restore; the
loginfetch `/etc/issue` banner and getty override never installed. The failure
was invisible (see BUG-003), so the restore looked flawless.

**Root cause:** `05-tweaks.sh` referenced `$HARDENING`, but that variable is a
plain assignment *inside `05-hardening.sh` only*. Every task runs as its own
`bash` process, so in `05-tweaks` the variable is undefined — and with
`set -Euo pipefail`, an unbound variable aborts the task at the first
reference. `$HARDEN_DIR` is the variable `lib.sh` actually exports.

**Fix:** `$HARDENING` → `$HARDEN_DIR` in `05-tweaks.sh`.

**How to prevent the class:** `selftest.sh` does `bash -n` (syntax) only —
it cannot catch runtime `set -u` landmines. Recommendation: run `shellcheck`
over `tasks/` before a restore (not installed on the reference box; adding it
is a one-apt change to `selftest.sh`).

---

## BUG-003 — the runner hid task failures

**Symptom:** a task exiting non-zero left nothing in `restore.log`; the 8440's
"system half ran flawlessly" was wrong — `05-tweaks` had died. Failures were
terminal-only and died with the session.

**Root cause:** `run_tasks()` ran `bash "$task"` without capturing stdout or
stderr. Task detail never reached the log.

**Fix:** tasks now run as `bash "$task" 2>&1 | tee -a "$LOG_FILE"` —
`pipefail` in the runners preserves the task's exit code, and all task output
lands in the log live. A future failing task leaves a trail you can email.

---

## BUG-004 — stale Mozilla repo key fingerprint

**Symptom:** every fresh restore warned
`Mozilla key fingerprint MISMATCH` (expected `…5CE3537168ED1`, got
`…5CE6DC6315A3`) and installed the key anyway.

**Root cause:** the kit pinned an outdated Mozilla signing key. Mozilla's
documented fingerprint for `packages.mozilla.org` is
`35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3` — the "got" value was correct all
along, the pin was the lie.

**Fix:** updated the pinned fingerprint in `02-repos.sh`.

**Note:** the "install anyway on mismatch" behavior is deliberate — a flaky
keyserver must not brick a whole restore (02-repos documents this). With the
pin corrected, a real mismatch still warns loudly.

---

## BUG-005 — plain-user `user-setup.sh`: the kit's own state was root-owned

**Symptom (2026-08-13, the 8440's re-test with the fixed kit):** the system
half (`sudo ./restore.sh`) ran clean, then the documented plain run
`./user-setup.sh` flooded the terminal with "Permission denied" — even though
the home itself was owned correctly.

**Root cause:** `restore.sh` truncates `restore.log`/`restore-errors.log`
**as root** and the system tasks create `backups/` **as root**, all inside the
kit directory. A subsequent *plain-user* per-user run then could not write any
of them: every `log()` line is `tee -a restore.log` (`lib.sh:44`) → "tee:
Permission denied" on every message, and `backup_and_copy` → `mkdir
backups/<ts>/…` → "Permission denied" on every backup. `settle_ownership` is a
no-op when not root, so it couldn't help. The two documented invocations
(`./user-setup.sh` in the VM walkthrough, `sudo ./user-setup.sh` in the table)
were even inconsistent — this bug is why.

**Fix (two layers):**
- `restore.sh`: after truncating the logs, `chown` `restore.log`,
  `restore-errors.log` and the `backups/` parent to the invoking user, so a
  plain per-user run finds its own state.
- `user-setup.sh`: when run without root and the kit's log isn't writable,
  fall back to `~/.doris-user-setup.log` instead of flooding stderr; and if
  the home itself isn't writable, die with one clear "run once with sudo"
  message instead of a wall of `mkdir` errors.

**Cost / note:** chowning the kit's state files to the user is safe (logs and
backups only — never the scripts themselves, which a user-owned kit already
owns). On a box already mid-restore, one
`sudo chown -R user:user ~/DORiS` heals kit state retroactively.

---

## BUG-006 — the welcome skipped straight into the browser menu

**Symptom (2026-08-13, the 8440's re-test):** on first login the welcome text
was gone and `doris-welcome` landed directly in the browser-setup menu — no
"press any key" hand-off, even though the same welcome had worked on the
previous install.

**Root cause (two layers):**
1. **Stale-key race.** `doris-welcome` runs in a terminal that Openbox launches
   at login. Keys the user types while the desktop/terminal is still starting
   sit in the tty input queue; when the script finally runs `read -n1`, it
   answers the "press any key" gate *instantly* with that old key — the queue
   doesn't care what the screen showed first. It "worked last time" because a
   race only fires when you hit the timing.
2. **Empty welcome text.** If `welcome.txt` came out empty, `[[ -s "$WELCOME" ]]`
   skipped the gate **entirely** — there was no hand-off to miss at all.

**Fix:**
- New `drain_input()` in `doris-welcome` — a non-blocking `read` loop that
  empties the tty queue *before* every interactive read, so only keys typed
  after the prompt is visible count.
- The gate now always runs when the marker is absent, showing a placeholder
  line instead of silently diving into the browser menu if `welcome.txt` is
  empty.

**Cost / note:** draining can't distinguish "typed during startup" from
"typed after the prompt" — it just resets the window to zero at each prompt.
That's the honest fix for a fundamentally racy interaction.

---

## BUG-007 — win+f never opened thunar, silently

**Symptom (2026-08-13, the 8440):** the `win+f` → thunar tweak was still not
applied after a plain `./user-setup.sh`, and no error appeared in
`restore-errors.log` (the plain run couldn't write the root-owned errors file
either — see BUG-005).

**Root cause:** task 10 ran `sudo update-alternatives --set x-file-manager
/usr/bin/thunar`. On a fresh net-install sudo prompts for a **password**; a
plain user half has no business calling it, the prompt is easy to miss, and
the failure was swallowed.

**Fix:** the system-wide alternative moved to task 04 (`04-assets.sh`) where
the system half is already root. The per-user half now only sets the
per-user `inode/directory` handler (`xdg-mime`, no sudo). Per-user setup no
longer needs root for this — the architectural rule: *system-wide → system
half; user-level → user half.*

**Cost / note:** a machine whose system half hasn't run (or re-ran) won't have
the alternative — that's correct: the user half shouldn't be doing root work.

---

## BUG-008 — browser assistant "detected" a profile that didn't exist yet

**Symptom (2026-08-13, the 8440):** in the browser assistant, hitting "1) Set
up Firefox" launched Firefox and ~1 second later declared *"Firefox profile
detected"* — before the user had gone through the first-run wizard. It then
ran the config and opened the first extension page, which landed
simultaneously with Firefox's own first-run setup.

**Root cause:** `ensure_profile`'s wait loop checked `pgrep` first, then fell
through to "profile exists?" — and `FF_GLOB` matched **`profiles.ini`**, which
Firefox writes at *spawn time*, before the profile is initialized. On the
first loop iteration the just-spawned process wasn't visible to `pgrep` yet,
so the `elif` matched instantly. `profiles.ini` was never a "real profile"
signal.

**Fix (browsers/post-login.sh):**
- `FF_GLOB` now matches the initialized profile's **`prefs.js`** (written only
  when the profile is actually created), not `profiles.ini`.
- The wait loop only accepts "profile detected" after the browser has been
  **seen running** (`seen=1`) **and** is now closed — so a spurious glob match
  during the spawn window can't fire early.

**Cost / note:** a profile dump (from the user's live box) contains `prefs.js`,
so restore-dump flows still take the "profile exists" shortcut as designed.

---

## BUG-009 — `cp -a` in write_root_file copied the checkout owner onto /etc

**Symptom (2026-08-13, the 8440):** `05-hardening` logged `auditd failed to
start.`, and 06-verify failed its `auditd is active` check (the restore's only
error). `journalctl -u auditd` said it plainly: *`/etc/audit/auditd.conf isn't
owned by root`*.

**Root cause:** `write_root_file()` in lib.sh copied kit files into `/etc`
with `sudo cp -a`. `cp -a` = `--preserve=all`, which keeps the **source
ownership** — and the source lives in `~/DORiS`, checked out by the *user*.
So every system file the kit dropped in place (`auditd.conf`, `nftables.conf`,
AppArmor profiles, sysctl drop-ins, cron, stubby, systemd units, and
`/usr/bin/loginfetch`) was owned by the checkout user, not root.

Auditd is the one daemon that *enforces* root ownership of its config — it
aborts on any other owner (a deliberate anti-privesc measure). That explains
the whole arc: mid-restore the daemon was already running from package install
(old root-owned config still in memory) so `systemctl enable --now` reported
success; after reboot auditd read the freshly-copied user-owned config and
refused. The earlier "audit.service failing at boot" report was blamed on the
dying drive — it was this bug all along.

**Fix (lib.sh):** after the copy, `sudo chown root:root "$dest"`. One line in
the one choke-point that writes system files.

**Cost / note:** forcing root:root is correct for every `write_root_file`
caller (they're all system paths). Beyond the auditd failure this closed a
real security smell: `loginfetch` runs as **root** at every tty login, and a
root-run `/usr/bin` binary owned by a normal user is a trivial local
privilege-escalation vector. The user half was already fine (it copies into
`~`, user-owned anyway).

---

---

## BUG-010 — browser wait loop never matched a running Firefox

**Symptom (2026-08-13, live-box test user `doris`):** the browser assistant
launched Firefox for its first run, the first-run wizard was completed, the
browser was closed — and the assistant never continued. No message, just a
hang. Re-launching and closing Firefox again didn't help. Ctrl-C killed it.
On the next login the menu option was picked again and it sailed through —
because by then the profile already existed, so the wait loop was never
entered.

**Root cause:** Debian's firefox package ships a tiny launcher ELF
(`/usr/lib/firefox/firefox`, the thing `/usr/bin/firefox` symlinks to) that
`execv()`s the real binary `/usr/lib/firefox/firefox-bin`. The running
process is therefore *named* `firefox-bin`, never `firefox`. The watcher
looped on `pgrep -x firefox`, which can never match, so `seen` stayed 0 and
the `elif (( seen )) && any_glob_ready` exit condition could never fire. The
loop then ran its full 1200-second budget and timed out — the "hang".

**Fix (browsers/post-login.sh):** a `browser_alive()` helper that matches
`firefox`, `firefox-bin`, and `firefox-esr` (the launcher execs the bin; ESR
ships that name directly; the plain name is what the wrapper is called in
some installs). It is now used for every process check: the first-run wait
loop, the already-running branch, `clear_stale_locks`, and
configure-firefox.sh's "close it first" guard. The stale-lock deletion
otherwise had the *reverse* danger: it would delete Firefox's SingletonLock
files while Firefox was actually running.

**Cost / note:** helium is unaffected — its main process really is named
`helium`. Verified live: `browser_alive firefox` returns true while
firefox-bin runs, false after close.

*Filed 2026-08-13 from a first-run walk-through of the browser assistant on
a live test user — the closest thing to a fresh install short of one.*

*Filed 2026-08-13 from the first machine-agnostic fresh-install test (the
8440). The net-install that found these was worth it: this is the only test
that counts.*

## BUG-011 — `x-file-manager` / `x-text-editor` never set on a fresh netinst

**Symptom (2026-08-16, first wiped-drive fresh net-install, the P53s):**
restore.sh completed with exactly one warning —
`[WARN] update-alternatives x-file-manager failed (is thunar installed?)`.
thunar *was* installed; the `--set` just never applied. `x-text-editor`
wasn't attempted at all, so it stayed unset too. The user had to set both
alternatives by hand afterwards.

**Root cause:** `update-alternatives --set <name> <path>` fails with
`error: no alternatives for <name>` (rc=2) when the *group* does not yet
exist. On a fresh netinst nothing has registered the `x-file-manager` or
`x-text-editor` groups — Debian only populates them when a desktop /
editor package lands, and the kit's `--set` cannot create a group.
(BUG-007's move of these tweaks into the system half was correct; the
`--set` mechanism itself was the blind spot.)

**Fix (tasks/system/04-assets.sh):** try `--set` first; on failure fall
back to `update-alternatives --install <link> <name> <path> 30`, which
creates the group, then `--set` again to force our choice. Both defaults
are now set by the system half:
  `x-file-manager -> /usr/bin/thunar` (priority 30)
  `x-text-editor  -> /usr/bin/subl`   (sublime-text, priority 30)
Verified the fallback path end-to-end on the fresh box with a throwaway
group (`--set` rc=2 → `--install` creates → `--set` succeeds → removed).

**Cost / note:** `--install` at priority 30 wins over any later DE that
registers a competing default at a lower priority; the trailing `--set`
makes the choice explicit anyway. The per-user half still only sets the
inode/directory xdg-mime handler (no sudo) per BUG-007.

*Filed 2026-08-16 from the first clean wiped-drive net-install — the P53s
dogfood. Proof is in the restoration.*

## BUG-012 — doris-welcome fires at EVERY login (self-disable never existed)

**Symptom (2026-08-31, after weeks of daily use):** the first-login welcome
pops up at every subsequent login; the user had to comment the autostart
line out by hand to stop it.

**Root cause:** `bin/doris-welcome` wrote a `welcome-shown` marker and the
autostart comment said "shows once, then self-disables" — but nothing
actually *checked* the marker before acting. Launcher mode unconditionally
spawned a terminal on every login; `--run` mode showed the welcome whenever
the marker was missing (which it stays if the window is closed without
pressing a key) and, even with the marker present, still opened a window
demanding a keypress just to print "Done. Have a nice day."

**Fix (bin/doris-welcome):** early `exit 0` on marker in BOTH modes —
the launcher exits before opening any terminal, and `--run` exits before
printing anything. Also fixed a `a || b && c` precedence bug in the yad
branch (replaced with a real `if`). The autostart line now stays in place
permanently and is genuinely inert after the first show: no file to
re-enable, nothing to comment out, a fresh user still gets the one-time
welcome. To see the welcome again by choice:
`rm ~/.config/doris/welcome-shown`.

*Filed 2026-08-31 from weeks of real daily driving — the bugs that survive
weeks are the ones no test harness thinks to look for.*

## BUG-013 — apparmor-review suggested commands that cannot work

**Symptom (2026-08-31, same weeks-long use):** the review reminder fired;
running the command it suggested, `aa-logprof -p helium-bin`, errored out.

**Root cause (two bugs in one):**
  1. `aa-logprof` has no `-p`/profile-selection flag — it walks every
     profile found in the audit log and you (S)kip the ones you don't
     want. The kit invented a flag and printed it in three places
     (bin/apparmor-review header + notification, the sublime-text profile
     header).
  2. The guidance said to enforce `helium-bin` — but helium-bin ships as a
     6-line `flags=(default_allow)` + `userns` stub attached to
     /opt/helium/helium. Enforcing it on a live box (2026-08-31) made
     Helium un-launchable; the browser needs real rules (SUID
     chrome-sandbox, namespace dance) that a stub doesn't carry.
     The user had to flip it back to complain.

**Fix:** all suggested commands now say plain `sudo aa-logprof` ((S)kip
what you don't want); the enforce step says `sublime-text` ONLY and
documents the helium-bin keep-in-complain rule with the reason. Same
wording propagated to tools/mkwelcome.sh (welcome text) and README.
Enforcing helium-bin returns to the roadmap only when a real profile is
written from actual aa-logprof output.

*Filed 2026-08-31, same dogfooding round as BUG-012.*

### BUG-013 addendum — enforce experiment (2026-08-31, live box, fully reversible)

Method: `aa-enforce helium-bin` → launch `/opt/helium/helium` → observe →
`aa-complain` back. Two-direction proof.

| mode | result |
|------|--------|
| enforce | dies within 8 s. stderr: `error while loading shared libraries: libdl.so.2: cannot open shared object file: Permission denied` |
| complain | launches fine (8 s survival check), test instance closed after |

Two findings worth keeping:

1. **No AVC records exist for the enforce failure.** The kernel never
   "killed" anything — ld.so's `open()` of libdl.so.2 returned EACCES and
   the loader exited cleanly. A silent clean exit, not a mediation kill:
   audit-only debugging would have shown *nothing* here. When a confined
   process "won't launch", read the process's own stderr, not just the
   audit log.
2. **Mechanism:** the 6-line stub (`flags=(default_allow)` + `userns` under
   `abi <abi/4.0>`) does not carry what the early library-load path needs
   (the execute-mmap `m` permission on shared libs in this kernel's feature
   set is the prime suspect). `default_allow` is not "a working browser
   profile"; it's a template. The cure stays the same: build a real
   profile from `aa-logprof` output before any enforcement.

Box returned to complain; no stray processes; live state identical to
pre-experiment.

### BUG-015 — SUDO_USER trusted in non-root runs (2026-09-04, live box, user "tracy")

**Found by:** the first live doc test — `sudo -iu tracy`, then
`./user-setup.sh` as tracy. Hard stop: `[ERROR] /home/bk is not writable
by bk - run once with: sudo ...`.

**Mechanism:** sudo stamps `SUDO_USER=<invoker>` into the environment of
EVERY command it runs — including `sudo -iu <user>` login shells. The kit
resolved the target as `CURRENT_USER="${SUDO_USER:-$(whoami)}"`, so a
`sudo -iu` session carried bk's identity into tracy's run: CURRENT_USER=bk,
CURRENT_HOME=/home/bk, unwritable by tracy → die. Empirically confirmed:
`sudo -iu tracy sh -c 'echo $SUDO_USER; id -un'` → `bk` / `tracy`.

The kit had conflated two meanings of sudo:
  * invoked-via-sudo AS ROOT  → SUDO_USER names the target (correct, needed)
  * logged-in-AS-user VIA sudo → SUDO_USER is stale garbage (must be ignored)

**Fix (lib.sh):** if we are root, trust SUDO_USER (fallback root); if we
are not root, trust `whoami` — you ARE the target user, always.

**Fix (user-setup.sh):** `--user` is now root-only; a plain run refuses it
(exit 2) instead of silently pointing the restore at someone else's home.

**Lesson:** sudo's environment is a note from your PAST self to the ROOT
shell. A login shell it drops you into is a fresh user with that note
still in their pocket. Never read the note unless you are the root it
was written for.

### BUG-016 — selftest false-positive on vendored lockd + --quiet hid the reason (2026-09-25, fresh restore off v1.3-era master)

**Found by:** machiner, first restore after the reinstall. Cloned the kit,
self-test hard-failed, restore refused, fell back to v1.2. With no detail
on screen — the report was "hard stop, fix the error"; the actual [HARD]
line naming the file never showed.

**Mechanism (two bugs stacked):**

1. The tokenizer check greps every `/home/<name>` in the kit and calls it
   a baked login home. Vendoring lockd 1.3 shipped lockd's OWN selftest,
   which builds a throwaway tree at `$t/home/Desktop` (that is lockd's
   key-backup destiny check: variable-anchored by construction). Grep
   can't see the `$t` — it only sees `/home/Desktop`, calls it a login
   home, and the restore gate dies on a path that is dynamic by
   definition. The check could not tell a test tree from a real home.
2. `tasks/system/00-check.sh` runs the selftest with `--quiet`, which at
   the time silenced the ok-lines AND the [HARD]/[WARN] lines. The one
   line that explained everything was pre-filtered. Verdict without
   evidence.

**Fix (tools/selftest.sh):** `$var/home/...` is extracted as its own form
(the regex alternation keeps it one token) and skipped — anchored to a
runtime variable IS tokenization, the exact property the check defends.
Plain `/home/name` flags exactly as before. And [HARD]/[WARN] lines print
in every mode now: silence is fine when there is nothing to say, and a
lie when there is.

**Fix (tasks/system/00-check.sh):** the die message points at the failing
check above it instead of gesturing vaguely.

**Proof:** fixture kit with a planted `/home/bob` still hard-fails (and
the line survives `--quiet`); the real kit self-tests 0/0; vendored
lockd's own selftest passes (rc=0, zero residue), so task 13's wiring
gate holds on fresh restores.

**Also settled while here:** the v1.3 TAG is green — the failure came
from the vendor commit after the tag, and `git clone` hands you master,
not a tag. The vendored bin/lockd is byte-identical to upstream lockd
main (cmp), so the fix went into the CHECK, never into a vendor copy
(vendored copies stay upstream-pure; editing them starts drift).

**Lesson:** a validator must be able to tell `$t/home` from `/home/bob`
before it stops a restore on the difference. Same family as BUG-002:
a typo in the safety harness shoots the patient.

### BUG-017 — scripts copy loop skipped dotfiles: every Thunar action died on fresh installs (2026-12-16, found during kit-vs-live audit)

**Symptom (fresh installs only):** `~/.local/share/scripts/` arrived with
the 14 visible category dirs but without `.common-functions.sh`,
`.pkg-map.sh` or `.po/`. Every category script sources the first of those
(298 files - 300 references counting the two dotfiles' self-mentions), so
right-click actions failed on the very first source line. A live box never
shows it: its dotfiles predate the restore loop.

**Root cause (tasks/user/10-config.sh):** `for item in "$ASSET_SCRIPTS/"*`
- a glob's `*` never matches names beginning with `.`. That is what
"hidden" means: the wildcard skips them, no permission involved. The
`home/` block already carried the cure (dual pattern + `case .|..` skip);
the scripts block never got it. Selftest couldn't catch it: it
syntax-checks what exists, never asserts what should have arrived.

**Fix:** the scripts loop now mirrors the `home/` block:
`for item in "$ASSET_SCRIPTS/".* "$ASSET_SCRIPTS/"*` with the explicit
`.`/`..` skip and the existing `-e` guard (literal patterns from an empty
dir fall through to the guard). Selftest grew a guard for the pattern.

**Proof:** real kit dir: old glob 14 entries, new glob 17 - the three dot
entries now covered (`.common-functions.sh`, `.pkg-map.sh`, `.po/`);
empty-dir safety 0 iterations; `bash -n` clean; selftest hard 0 warn 0.
Same round adopted the live `.common-functions.sh` v30.16.3 over the
kit's v30.15.1 (live newer: Wayland DISPLAY detection, field-separator
newline conversion for paths with spaces, `$SCRIPT_DIR` quoting) -
sanitize-checked, no personal strings.

**Lesson:** "hidden" is a glob rule, not a permission - any
`for x in dir/*` loop in the kit is a dotfile-omission bug waiting. The
copy loops in config/bin/Pictures share the pattern but ship no
top-level dotfiles today (latent, flagged). And a validator that only
reads what is present cannot see what is missing.

### BUG-018 — weather config comments shifted every field on fresh restores (2026-12-17, new user "lola")

**Symptom:** after restoring credentials into `~/.config/weather_sh.rc`,
the Ctrl+U weather output and the Openbox Weather pipemenu died with
`forecast.sh: line 270: [: -le: unary operator expected` and
`line 279: [: : integer expression expected` (plus `line 93: too many
arguments`). The weather command and pipemenu had both been working on
the original box.

**Root cause:** `bin/weather.sh` and `bin/forecast.sh` read the config by
fixed line position (`line[0]=apiKey`, `line[1]=location`,
`line[2]=degree`, `line[3]=icons`, `line[4]=colors`). The kit template
`config/weather_sh.rc` carried two human-readable `#` comment lines at
the top (the live box's own file was the bare 5-line version). Every
field shifted left: the comment became the API key, the real key became
the location, the city became the degree unit, and the colors flag stayed
true. The API call returned an empty payload, no forecast dates were
parsed, and the empty comparisons blew up at lines 270/279. Fresh
restores only — live configs hid it, same class as BUG-017.

**Fix:** both scripts now filter blank lines and `#` comment lines before
indexing (`grep -vE '^[[:space:]]*(#|$)'`), quote the empty-key check,
and treat the `YOUR_OWM_API_KEY` placeholder as unconfigured. The kit
template is a clean 5-line file (`YOUR_OWM_API_KEY`,
`YOUR_CITY_ID_OR_NAME`, `f`, `True`, `True`), and `tools/selftest.sh`
gates that the template still has exactly 5 positional fields with the
placeholder first.

**Lesson:** positional config formats and comment headers don't mix;
either the parser must ignore comments or the template must never carry
them. Syntax checks pass either way because the script is valid — only
the field indices are wrong.

### BUG-019 — restored Openbox keybinds stayed dark until relogin (2026-12-17, new user "lola")

**Symptom:** Ctrl+Alt+P did nothing after `./user-setup.sh` on a running
desktop; it only started launching `~/bin/pick.sh` after logging out and
back in.

**Root cause (two layers):**
1. Openbox reads `rc.xml`/`menu.xml` once at startup (or on
   `--reconfigure`). Restoring into a live session overwrote the files but
   never told the running WM to reload them.
2. The newly created user's `~/.profile` only adds `~/bin` to PATH if the
   directory already exists at login. Before the restore it doesn't, so
   the running Openbox's environment has no `~/bin` — bare commands like
   `pick.sh` in `rc.xml` fail even after a reload.

**Fix:** `user-setup.sh` now runs `openbox --reconfigure` (as the target
user when invoked via sudo, only if that user's Openbox is running and a
display is reachable), so restored keybinds/menus go live immediately;
all kit-shipped `~/bin` commands in `rc.xml` are addressed as `~/bin/...`
so they no longer depend on the WM's PATH.

**Lesson:** a restore into a live session is a different contract from a
fresh boot; file-on-disk is not the same as loaded configuration, and a
login shell's PATH is frozen from when it started.


### BUG-020 — shared /tmp weather cache collides between users (2026-12-17, user "lola")

**Symptom:** after BUG-018 was fixed, Ctrl+U on lola's desktop showed
`forecast.sh: line 147: /tmp/fore-4954677.json: Permission denied` (and
the matching weather error).

**Root cause:** `weather.sh` and `forecast.sh` cached API responses at
`/tmp/wth-$defaultLocation.json` and `/tmp/fore-$defaultLocation.json`
with no per-user isolation. On a shared box, two users watching the same
city both resolve to the same path; the second user cannot overwrite the
first user's file. Before BUG-018, lola accidentally used her API key as
the location, so the filename was unique and the clash was hidden.

**Fix:** default cache names now include the numeric UID:
`/tmp/wth-${UID}-$defaultLocation.json` and
`/tmp/fore-${UID}-$defaultLocation.json`. Explicit `-p CachePath` is
left under the caller's chosen directory.

**Proof:** as lola with a fresh `UID`-scoped cache file, both scripts
read the cache and rendered clean weather/forecast output without
touching machiner's `/tmp/*-4954677.json`.

### BUG-021 — `setup-printer -i` / `-q` with no argument hung forever (2026-12-21, community tester)

**Symptom:** `setup-printer -i` (or `-q`) with nothing after it hung
instead of erroring. No message, no exit — the kind of hang that makes a
user reach for Ctrl+C and blame the script or the printer.

**Root cause:** `-i) EXPLICIT_IP="$2"; shift 2 ;;` ran `shift 2` with only
one argument left. `shift 2` fails and does not shift anything, the loop
re-reads `-i`, and repeats forever. `-q` had the same shape.

**Fix:** validate the value before consuming it:
`[[ -n "${2:-}" ]] || { echo "setup-printer: -i needs an IP" >&2; exit 1; }`
(and the matching message for `-q`) before assigning and `shift 2`.

**Proof:** stubbed test with `timeout 5`: `-i` and `-q` each print their
error and exit 1 immediately; `bash -n` clean; kit selftest 0/0.

**Lesson:** a `shift N` that fails is a no-op, so a `while [[ $# -gt 0 ]]`
parser keeps seeing the same option. Validate the argument count before
shifting.

### BUG-022 — `setup-printer` matched the wrong queue by IP prefix (2026-12-21, community tester)

**Symptom:** with a printer on `192.168.1.110` already installed, running
`setup-printer -i 192.168.1.11` reported "printer already installed" and
quit — for a printer that was not installed at all.

**Root cause:** the idempotency check was `lpstat -v | grep "$IP"`. The
plain substring grep cannot tell `//192.168.1.11:` from
`//192.168.1.110:`, so `.11` matched `.110`'s URI.

**Fix:** match the IP inside the device URI with a fixed-string flag:
`lpstat -v | grep -F "//$IP:" | head -1`. Same pass: auto-discovery now
prints `using discovered printer '<name>' at <ip> (if that's the wrong
one, pass -i <ip>)` instead of silently picking the first printer it sees,
saving a test page on the printer down the hall.

**Proof:** stub `lpstat -v` with an existing `.110` queue: `.11` proceeds
to `lpadmin`; an exact `.11:` queue still short-circuits as already
installed without calling `lpadmin`; multi-printer discovery output names
the chosen host and IP plus the `-i` hint.

**Lesson:** IP addresses are not substrings — anchor the match to its URI
delimiters (`//<ip>:`) before deciding a device already exists.

### BUG-023 — live-config xinit hook raced DORiS `.profile` startx (2026-12-23, ticket 04)

**Symptom:** With the full live desktop package set, X could be started by live-config's `/etc/profile.d` xinit loop before DORiS `~/.profile` got its turn, leaving two competing startx paths.

**Root cause:** `xinit` is in the DORiS core package list; live-config's `0140-xinit` component generates its own tty1 startx loop when xinit is installed, even though DORiS already starts X from `~/.profile`.

**Fix:** Add `nox11autologin` to `--bootappend-live` so live-config skips its xinit hook and DORiS `~/.profile` owns tty1 startx; keep `autologin` for tty login.

**Proof:** Final QEMU BIOS+UEFI proof lands in the Openbox desktop with welcome; `.profile` contains the tty1 startx path; static gate asserts `nox11autologin`.

### BUG-024 — external HTTPS apt repos failed before ca-certificates was installed (2026-12-23, ticket 04)

**Symptom:** live-build's chroot_archives stage failed TLS verification for Mozilla/Helium/Sublime repos with `certificate verify failed` before package installation.

**Root cause:** The minimal debootstrap root has no CA trust bundle yet; external HTTPS sources are configured before package lists install, and copying a host bundle alone did not make apt's GnuTLS path trust it.

**Fix:** After `lb bootstrap` and before `lb chroot`, install `ca-certificates` inside the chroot from Debian http; keep `ca-certificates` in the live extras list.

**Proof:** Clean build fetches all three external repo indexes and installs `firefox`, `helium-bin`, `sublime-text`; ISO proof passes.

### BUG-025 — proof-check false-positived on icon/emacsen paths (2026-12-23, ticket 04)

**Symptom:** Full core image proof failed with `squashfs payload contains installer/memtest paths` even though no installer existed.

**Root cause:** The broad regex matched Papirus's `debian-installer-launcher.svg` icon and `emacsen-common/packages/install/*` scripts.

**Fix:** Narrow the squashfs path check to actual installer/memtest artifacts (`install/vmlinuz`, `install/initrd`, memtest binaries) and keep the dpkg package-status check for `debian-installer`/memtest packages; keep synthetic negative fixtures.

**Proof:** `proof-selftest.py` rejects synthetic installer/memtest/persistence fixtures; full ISO proof passes.

### BUG-026 — live overlay baked developer Geany session paths (2026-12-23, ticket 10 review)

**Symptom:** `config/geany/session.conf` was copied into the live user's home with `/home/$USER/...` tokenized to `/home/doris/...`, leaving dead developer project paths (`madcarters`, `browsah`, `.opencode/node_modules`) baked into the image.

**Root cause:** Tokenization renamed the home prefix but did not distinguish developer session state from portable config.

**Fix:** Exclude `config/geany/session.conf` from the live overlay; add build-selftest/proof-check guards rejecting developer session markers.

**Proof:** `build-selftest.sh` fails if the session file/markers appear; final ISO proof rejects `home/doris/.config/geany/session.conf`.

### BUG-027 — live disc had empty /etc/resolv.conf until manually edited (2026-12-24, live release feedback)

**Symptom:** On real hardware the live desktop had no DNS until adding `nameserver 192.168.1.1` to `/etc/resolv.conf` (`rslv`).

**Root cause:** The live image shipped an empty regular `/etc/resolv.conf` and no explicit NetworkManager resolver policy (`dns=default`/`rc-manager=file`), so DHCP-supplied resolvers were not reliably written.

**Fix:** Ship `/etc/NetworkManager/conf.d/00-doris-live-dns.conf` with `dns=default` and `rc-manager=file`; hook resets `/etc/resolv.conf` to a writable regular file.

**Proof:** Runtime QEMU proof asserts `/etc/resolv.conf` has a nameserver and name resolution succeeds; static/build checks assert the config; proof-selftest rejects missing config/DNS markers.

**Follow-up (real hardware):** The router DHCP did not supply a resolver, leaving `/etc/resolv.conf` empty even though NetworkManager was connected. Added `/etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback`: if NM/DHCP leaves no nameserver, prefer the IPv4 default gateway (router resolver) first, then append `nameserver 9.9.9.9` as public secondary; if DHCP supplied a nameserver, leave it untouched. Dispatcher events can race the default route and earlier fallback text can mask a later gateway, so the script retries briefly for the route and marks its own output (`# doris-live-dns-fallback`) so later events upgrade public-only fallback to gateway-first. Build-selftest hermetically covers gateway/no-gateway/DHCP/stale-fallback branches (with a stub `ip`); runtime proof exercises the dispatcher in the booted guest and asserts first nameserver equals default gateway; proof/static check the packaged script.

### BUG-028 — x-file-manager / x-text-editor alternatives missing on live disc (2026-12-24, live release feedback)

**Symptom:** Win+E/Win+F did nothing on the live disc; no `x-file-manager`/`x-text-editor` alternative existed.

**Root cause:** The restore task `tasks/system/04-assets.sh` sets these alternatives, but the live build only copied assets and never ran the equivalent alternatives action.

**Fix:** `0300-live-hardening.chroot` installs `x-file-manager -> /usr/bin/thunar` and `x-text-editor -> /opt/sublime_text/sublime_text` at priority 210, failing the build if either binary is missing.

**Proof:** Static gate checks the hook lines; runtime proof resolves both alternatives; negative fixtures reject missing hook lines/markers.

### BUG-029 — removable devices not shown: missing user D-Bus session (2026-12-24, live release feedback)

**Symptom:** Plugged-in USB drives did not appear in Thunar on the live disc. Locally devices show fine even though `thunar-volman` and `gvfs-fuse` are NOT installed.

**Root cause:** The live image lacked `dbus-user-session` (present on the full local Debian install, omitted from `packages/core.list`). Without it there is no `/run/user/1000/bus` systemd user D-Bus session, so `gvfs-udisks2-volume-monitor` (from `gvfs-daemons`) never activates and Thunar's GVolumeMonitor has no removable devices. `gvfs-backends` was already present; `thunar-volman`/`gvfs-fuse` were a false trail.

**Fix:** Add `dbus-user-session` to `packages/core.list`; remove the accidental `thunar-volman`/`gvfs-fuse` additions (not needed for visibility). Live package derivation picks up `dbus-user-session`.

**Proof:** Squashfs status requires `dbus-user-session`, `gvfs-backends`, `gvfs-daemons`, `udisks2`; static gate requires `dbus-user-session` and excludes `thunar-volman`/`gvfs-fuse`; runtime proof asserts session bus socket, systemd user manager, and activated `gvfs-udisks2-volume-monitor` + `udisksd`; negative fixtures reject missing package and missing runtime markers.

### BUG-030 — live desktop clock stuck in UTC (2026-12-24, live release feedback)

**Symptom:** The live panel clock was hours off for an EST user because the image defaulted to `Etc/UTC` and had no automatic location detection.

**Root cause:** A live image has no installer timezone selection and no offline way to infer the user's zone; also `systemd-timesyncd` was absent from the live package set.

**Fix:** Keep timezone handling offline per project rules: add a live-only TIMEZONE warning + copyable `sudo timedatectl set-timezone America/New_York` remedy at the bottom of the welcome; add `systemd-timesyncd` to `packages/core.list` and enable it in the live hook. Add the user theme-flip crontab block for `doris` as a demo nicety and prove cron/crontab/timezone-warning presence.

**Proof:** Static gate checks welcome remedy, core.list timesyncd, hook enable/crontab lines; runtime proof asserts timesyncd enabled and cron active + theme-flip crontab; proof-selftest negative fixtures reject missing timezone warning/runtime markers.

### BUG-031 — LibreOffice opened with fallback/light controls on a fresh DORiS user (2026-12-27)

**Symptom:** On a fresh user (`brenda`), LibreOffice Calc/Writer showed generic light UI controls and warned that fallback UI controls were in use even though `libreoffice-gtk3` was installed.

**Root cause:** `home/.profile` forced `SAL_USE_VCLPLUGIN=gen`, selecting the generic X11 VCL backend instead of GTK3. That bypassed the DORiS GTK theme entirely (`config/gtk-3.0/settings.ini`).

**Fix:** Set `SAL_USE_VCLPLUGIN=gtk3` in `home/.profile`; `libreoffice-gtk3` is already in `packages/core.list`, so restored and live systems have the backend.

**Proof:** Fresh user setup copies `home/.profile` to `~/`. The VCL selector is `gtk3` and the required package is present; re-run `./user-setup.sh` (or re-login) for an existing user to pick up the fixed profile.

### BUG-032 — user-setup re-backed up and re-copied unchanged files after pull (2027-01-01)

**Symptom:** After a user's initial `user-setup.sh`, a later `git pull` + rerun backed up and replaced every restored file (`.bashrc`, `~/.config`, `~/bin`, scripts, wallpapers), churning backups and risking user modifications being lost.

**Root cause:** Task 10 used unconditional `backup_and_copy`/`backup_and_copy_dir`; no per-file installed state existed. `copy_if_changed` existed but was only used by task 12, and raw comparison would misread tokenized config as changed anyway.

**Fix:** Manifest-backed sync in task 10 (`~/.config/doris/installed-files.tsv`): install missing; skip untouched unchanged content+mode with no backup; backup/update untouched files when kit changed; leave user-edited files alone (warn when the kit also changed); install new files; prune removed kit entries while leaving user copies; render tokens via shared `apply_tokens`; write manifest on EXIT so abnormal exits still persist applied updates. Task 12 only fills a missing `doris-welcome` fallback; task 13 skips rewriting `uca.xml` when lockd actions are already present. `tools/user-restore-selftest.sh` proves pre-manifest adoption/local preservation, no-op rerun, content+mode kit updates, local content/mode preservation, new-bin-only changes, removed files, spaces in filenames, and task 12 no-clobber; wired into `tools/selftest.sh`.

**Proof:** `tools/selftest.sh` green including the new user-restore selftest.


### BUG-033 — welcome could replay after pull or terminal close (2027-01-01)

**Symptom:** After the welcome had been displayed once, closing the terminal without pressing a key (or a no-terminal plain `cat` fallback) left no marker, so a later login/pull could show the welcome again. Task 12 also re-added its autostart line after the welcome had been shown if the user removed it, and rewrote unchanged `welcome.txt` on every run.

**Root cause:** `doris-welcome --run` touched `welcome-shown` only after the keypress; the launcher's plain `cat` path never touched it; task 12 only grepped `autostart` and did not consult the marker. `mkwelcome.sh > welcome.txt` always rewrote the generated file.

**Fix:** `claim_welcome()` atomically claims the marker before display in all paths; task 12 skips autostart re-arming when the marker exists and writes `welcome.txt` only when rendered content differs. Live fallback copy synced. `tools/user-restore-selftest.sh` blocks real `doris-welcome --run` on a FIFO and proves the marker exists while it is still waiting; then verifies a pull-refreshed welcome text does not re-launch/re-print, and task 12 does not re-arm a removed autostart line after the marker. Task 13 also skips `update-mime-database` on no-op reruns and no longer claims every step writes only after checking (its `lockd --update-age` check still runs).

**Proof:** `tools/selftest.sh` green including `user restore selftest` and `runtime selftest`; live build/proof selftests green.


### BUG-034 — lockd re-ran full setup and leaked notification pop-ups on every pull (2027-01-01)

**Symptom:** After the initial DORiS run, a pull + `user-setup.sh` sent a burst of desktop notifications and made task 13 look like a fresh lockd setup every time.

**Root cause:** Task 13 unconditionally ran `lockd --selftest` and `lockd --update-age`. Lockd's selftest has failure-fixture cases that call `notify`; with the live desktop `DISPLAY` inherited, they hit real `notify-send` (many pop-ups), and the age update did a network check each rerun. The selftest's fixed `HOME` did not isolate the desktop notification path.

**Fix:** `bin/lockd --selftest` unsets `DISPLAY`/`WAYLAND_DISPLAY` so only explicit test stubs with `DISPLAY=:0` notify; failure fixtures no longer leak regardless of caller environment. Task 13 stores a hash stamp in `~/.config/doris/lockd-verified`; after one verified+wired pass for that script hash, reruns exit immediately with no lockd calls, no update-age fetch, no cron/mime/desktop/UCA/keybind checks or writes, and no notifications. A changed `bin/lockd` re-verifies once; a legacy wired pre-stamp install records the stamp and exits without action. Task 13's internal update call suppresses desktop notifications. Runtime selftest proves first run wires, second run short-circuits, and a stamp-removed legacy rerun records state with zero lockd calls, zero mime churn, and unchanged `uca.xml`/backup mtimes. `bin/lockd --selftest` with `DISPLAY=:0` and a logging `notify-send` stub leaves the log empty.

**Proof:** `bin/lockd --selftest` (with a logging notify-send stub and `DISPLAY=:0`) leaves the log empty; `tools/selftest.sh`, live build/proof selftests green.
