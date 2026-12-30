# 2026 machiner opencode
"""Shared proof contract for the DORiS live-disc capture/proof scripts."""
import re

SHOTS = {
    "menu-early": 7.0,
    "menu-late": 10.0,
    "desktop": 70.0,
    "runtime": 146.0,
}
KEY_ACTIONS = (
    ("switch-tty2", 72.0, "ctrl-alt-f2"),
)
RUNTIME_CMD = "echo USER $(id -un) HOST $(hostname) SUDO $(sudo -n id -un); sudo -n nft list ruleset|grep -q 'policy drop'&&echo NFT; echo KPTR $(sudo -n sysctl -n kernel.kptr_restrict) DMESG $(sudo -n sysctl -n kernel.dmesg_restrict); grep -q 64M /etc/systemd/journald.conf&&echo JOURNAL; test -x /usr/bin/loginfetch&&grep -q DORiS /etc/issue&&echo LOGIN; test -f /etc/xdg/autostart/notification-daemon.desktop&&echo NOTIFY; ip route|grep -q default&&getent hosts deb.debian.org>/dev/null&&echo NET; grep -q '^nameserver ' /etc/resolv.conf&&echo DNS; rm -f /tmp/doris-dns-probe; DORIS_RESOLV_CONF=/tmp/doris-dns-probe sh /etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback eth0 up; [ \"$(grep -m1 '^nameserver ' /tmp/doris-dns-probe|cut -d' ' -f2)\" = \"$(ip -4 route show default|cut -d' ' -f3)\" ]&&echo DNSOK; [ $(readlink -f /usr/bin/x-file-manager) = /usr/bin/thunar ]&&echo FM; [ $(readlink -f /usr/bin/x-text-editor) = /opt/sublime_text/sublime_text ]&&echo TE; test -x /etc/NetworkManager/dispatcher.d/90-doris-live-dns-fallback&&echo DNSFB; systemctl is-enabled systemd-timesyncd.service >/dev/null 2>&1&&echo NTP; systemctl is-active --quiet cron&&crontab -l 2>/dev/null|grep -q doris-theme-flip&&echo THEMECRON; dpkg -s dbus-user-session|grep -q 'Status: install ok installed'&&echo DUSBUS; test -S /run/user/$(id -u)/bus&&echo SBUS; systemctl --user show-environment >/dev/null 2>&1&&echo USERMGR; dbus-send --session --print-reply --dest=org.freedesktop.DBus / org.freedesktop.DBus.StartServiceByName string:org.gtk.vfs.UDisks2VolumeMonitor uint32:0 >/dev/null 2>&1&&pgrep -x gvfs-udisks2-vo >/dev/null&&pgrep -x udisksd >/dev/null&&echo VOLMON"
RUNTIME_AT = 75.0

BLURB = "Welcome to DORiS - bespoke digs for your Debian rig"
WELCOME_MARKERS = ("later, bitches!", "press any key to continue")
USERNAME = "doris"
HOSTNAME = "DORiS"
SUDO_EXPECT = "root"
FORBIDDEN_MENU = r"\b(install|memtest|fail[- ]?safe|utilities)\b"
BOOT_ENTRY_LABEL = "Boot DORiS Live"
BOOT_ENTRY_PATTERNS = (
    r"\s+".join(re.escape(part) for part in BOOT_ENTRY_LABEL.lower().split()),
)
GRUB_TIMEOUT = 10
SYSLINUX_TIMEOUT = 100


def shot_entry(name: str, time: float, png: str, ppm: str = "") -> dict:
    return {"name": name, "time": time, "png": png, "ppm": ppm}


def typed_event(text: str, at: float) -> dict:
    return {"text": text, "at": at}


def manifest(mode: str, iso: str, accel: str, shots: list[dict],
             typed: dict | None = None) -> dict:
    data = {"mode": mode, "iso": iso, "accel": accel, "shots": shots}
    if typed is not None:
        data["typed"] = typed
    return data
