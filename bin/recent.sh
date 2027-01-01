#!/bin/sh
# Compatibility wrapper: the recent-files pipe menu now lives in recent.py
# (refreshed from BunsenLabs bl-recent-files-pipemenu).
# With no arguments keep the old menu default: newest first, 15 entries.
[ "$#" -eq 0 ] && set -- -r -l 15
exec "$(dirname "$0")/recent.py" "$@"
