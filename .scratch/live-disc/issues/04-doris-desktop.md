# 04: Full DORiS desktop on the live disc

**What to build:** The live image boots straight from automatic login into the real DORiS Openbox desktop with all core digs: packages derived from the restoration kit, vendor hardware support, tokenized DORiS configs/scripts/dotfiles/icons/wallpapers, working panel/window manager/keybinds, first-login welcome and what-it-is documentation. The session stays RAM-only.

Blocked by: 03

Status: resolved

- [x] The live package set is derived from the restoration kit's core package list plus the same amd64 vendor microcode/VA-API support, with optional extras excluded.
- [x] The live user `doris` receives the DORiS configs, dotfiles, `~/bin`, local share assets, and wallpapers with identity tokens resolved and no developer paths or credentials baked in.
- [x] Automatic login runs the DORiS `~/.profile` tty1 `startx` path and starts the Openbox desktop with panel, wallpaper, keybinds, and a generated first-login DORiS welcome without any manual step or shell-prompt hang.
- [x] The QEMU proof boots to the live desktop, confirms Openbox and the DORiS welcome are present, confirms representative DORiS identity/bin/config content works for `doris`, and confirms no persistence or installer behavior is present.
- [x] The kit self-test and live static checks pass.
