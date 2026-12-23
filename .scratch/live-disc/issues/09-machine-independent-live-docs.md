# 09: Machine-independent live welcome and what-it-is

**What to build:** Generate the live first-login welcome and `what-it-is.md` from explicit live context so they do not bake build-host DNS/router posture, do not claim hardening that is not active, and do not require brittle post-processing of generated text.

Blocked by: 04

Status: resolved

- [x] Kit welcome/doc generators accept an explicit live mode (preserving normal restore behavior) and produce live-appropriate security/posture copy without reading host `/etc/doris` state.
- [x] Live build removes the `what-it-is.md` line-index regex rewrite and passes live context directly.
- [x] Build-selftest asserts live welcome/doc contain no host router/DNS or un-applied hardening claims and contain the expected live identity/title.
- [x] Final ISO proof confirms the generated files in the image.
