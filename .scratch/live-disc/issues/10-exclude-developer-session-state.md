# 10: Exclude developer session state from live overlay

**What to build:** Stop baking developer-specific recent-file/session state (such as `config/geany/session.conf`) into the live overlay; tokenizing `/home/$USER` to `/home/doris` must not turn dead developer project paths into live-user paths.

Blocked by: 04

Status: resolved

- [x] Build overlay excludes developer-specific session/project files, including `config/geany/session.conf`.
- [x] Build-selftest asserts the overlay has no developer project/session markers (`madcarters`, `browsah`, `.opencode/node_modules`) and no stale session file.
- [x] Final ISO proof confirms the live image has no developer session paths baked in.
