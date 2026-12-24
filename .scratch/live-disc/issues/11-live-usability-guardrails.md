# 11: Live usability guardrails and post-release fixes

**What to build:** Fix the three usability regressions found in the published live disc and bake their checks into future live builds: DHCP DNS must populate `/etc/resolv.conf`; desktop alternatives must point `x-file-manager` to thunar and `x-text-editor` to sublime_text; removable-device visibility must work via `dbus-user-session` + `gvfs-udisks2-volume-monitor`/`udisksd` (not `thunar-volman`/`gvfs-fuse`).

Blocked by: 06

Status: resolved

- [x] Live NetworkManager config writes DHCP resolvers directly to `/etc/resolv.conf` (`dns=default`, `rc-manager=file`).
- [x] Live hardening hook installs `x-file-manager -> /usr/bin/thunar` and `x-text-editor -> /opt/sublime_text/sublime_text` at priority 210.
- [x] Live image includes `dbus-user-session` from `packages/core.list`; `thunar-volman` and `gvfs-fuse` are not required and are removed from core.list.
- [x] Static/build gates check the live DNS config, alternative wiring, and hardening overlay; negative fixtures reject missing pieces.
- [x] QEMU BIOS+UEFI runtime proof asserts DNS nameserver, alternatives, `dbus-user-session`, session bus/user manager, and `gvfs-udisks2-volume-monitor`/`udisksd` from the booted image, with negative controls.
- [x] Fresh rebuild and full proof pass on the fixed ISO.
