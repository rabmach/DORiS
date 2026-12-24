# 12: Live timezone guidance, NTP sync, and theme-flip cron

**What to build:** Keep the live timezone offline and honest: warn at the bottom of the live welcome that the session starts in UTC and give a copyable `timedatectl set-timezone` remedy; include and enable `systemd-timesyncd` so the clock itself syncs; install the same theme-flip crontab schedule as user task 10 for `doris` so the demo can show the theme magic.

Blocked by: 11

Status: resolved

- [x] Live welcome carries the UTC warning and `timedatectl set-timezone America/New_York` remedy at the bottom.
- [x] `systemd-timesyncd` is in `packages/core.list`, enabled by the live hook, and checked by the proof.
- [x] `cron` is present/enabled and the live `doris` crontab contains the `doris-theme-flip` block; proof asserts cron active + crontab present.
- [x] Static/build/proof selftests cover the new welcome text, NTP/cron wiring, and negative fixtures.
- [x] Rebuilt local candidate passes BIOS+UEFI proof.
