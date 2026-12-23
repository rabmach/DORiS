# 08: Static gate covers live desktop assets and overlay

**What to build:** Extend the static live gate so ticket 04 desktop/asset requirements fail fast before a full image build, instead of relying only on build-selftest.

Blocked by: 04

Status: resolved

- [x] Static gate checks required authored desktop assets and kit sources (dotfiles, Openbox config/autostart, `~/bin` tools, scripts, wallpapers, icons/themes/fonts, welcome/doc generators).
- [x] Static gate checks build overlay generation covers those sources, bakes `$USER`/`$HOSTNAME`, removes backups, makes `.xinitrc`/autostart executable, and generates welcome/what-it-is.
- [x] Static-selftest rejects a fixture with a missing desktop asset or missing overlay requirement.
- [x] README documents all static gates, including build-selftest.
