# 05: DORiS system digs and hardening on the live disc

**What to build:** The live boot carries the restoration system's meaningful system-level digs: default-deny nftables firewall with the documented opt-in VPN rules, neutral sysctl drop-ins, journald caps, tty/loginfetch and X autostart behavior, notification support, and the remaining machine-independent system tweaks. Networking still comes up correctly on first boot and nothing leaks secrets into the image.

Blocked by: 04

Status: resolved

- [x] On a booted live image, nftables is active with the DORiS default-deny rules, outbound DNS/DHCP/TCP allowlist, and the commented VPN opt-in lines.
- [x] The machine-independent DORiS system hardening and performance settings (sysctl, journald caps, tty/loginfetch/X behavior, notification daemon, and welcome wiring) are present and active as appropriate for a live session.
- [x] Networking works on first boot under QEMU after hardening is applied, with DNS resolved according to the live network posture and no regression to the documented restoration posture.
- [x] The live image contains no bundled credentials, SSH/private keys, personal usernames, or developer hostnames; the catch-all secret scan and kit self-test are clean.
- [x] The boot-proof test verifies the active hardening state and live networking from inside the booted image.
- [x] Live `welcome.txt` and `what-it-is.md` truthfully reflect the hardening that is active in the live image (no un-applied claims).
