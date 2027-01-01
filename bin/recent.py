#!/usr/bin/env python3
# bl-recent-files-pipemenu - Openbox recent-files pipe menu
# Copyright (C) 2016 Jens John <dev@2ion.de>
# Adapted by DORiS from BunsenLabs bunsen-pipemenus (carbon)
#   https://github.com/BunsenLabs/bunsen-pipemenus
# Ported from Lua to Python 3 stdlib so DORiS needs no Lua dependencies.
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.

import argparse
import os
import posixpath
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET

EMPTY_XBEL = '''<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0"
      xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks"
      xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
</xbel>
'''


def local_name(tag):
    return tag.rsplit('}', 1)[-1]


def decode_url(text):
    # Doubling underscores keeps Openbox from treating them as menu mnemonics.
    text = text.replace('_', '__')
    if '%' in text:
        text = urllib.parse.unquote(text)
    return text


def quote(value):
    # Match Lua's %q style double-quoted command arguments.
    return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n').replace('\r', '\\r') + '"'


def clean_executable_name(exec_value):
    match = re.search(r"[^'\s^]+", exec_value or '')
    return match.group(0) if match else 'xdg-open'


def detect_xbel_path(explicit=None):
    if explicit:
        return explicit
    xdg_data_home = os.environ.get('XDG_DATA_HOME')
    candidates = []
    if xdg_data_home:
        candidates.append(os.path.join(xdg_data_home, 'recently-used.xbel'))
    home = os.environ.get('HOME', '')
    candidates.append(os.path.join(home, '.local', 'share', 'recently-used.xbel'))
    candidates.append(os.path.join(home, '.recently-used.xbel'))
    for candidate in candidates:
        if os.access(candidate, os.R_OK):
            return candidate
    return None


def application_command(bookmark):
    apps = [elem for elem in bookmark.iter() if local_name(elem.tag) == 'application']
    if not apps:
        return None
    return apps[-1].attrib.get('exec')


def add_item(menu, label, command, argument):
    item = ET.SubElement(menu, 'item', {'label': label})
    action = ET.SubElement(item, 'action', {'name': 'Execute'})
    cmd = ET.SubElement(action, 'command')
    cmd.text = quote(command) + ' ' + quote(argument)
    return item


def add_clear_item(menu, xbel_path):
    # Upstream clears by removing the XBEL; retain the old --clear path too.
    add_item(menu, 'Clear recent files', 'rm', xbel_path)
    ET.SubElement(menu, 'separator')


def add_items_from_xbel(menu, xbel_path, reverse_output, limit, override_cmd):
    try:
        root = ET.parse(xbel_path).getroot()
    except (OSError, ET.ParseError) as exc:
        print('recent.py: cannot read %s: %s' % (xbel_path, exc), file=sys.stderr)
        return
    entries = []
    for bookmark in root.iter():
        if local_name(bookmark.tag) != 'bookmark':
            continue
        href = bookmark.attrib.get('href')
        if not href or not href.startswith('file://'):
            continue
        exec_value = application_command(bookmark)
        command = override_cmd or clean_executable_name(exec_value)
        label = decode_url(posixpath.basename(href))
        entries.append((label, command, href))
    if reverse_output:
        entries.reverse()
    for label, command, href in entries[:limit] if limit is not None else entries:
        add_item(menu, label, command, href)
    if not entries:
        add_empty_message(menu)


def add_empty_message(menu):
    ET.SubElement(menu, 'item', {'label': 'No recently used files.'})


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog=os.path.basename(sys.argv[0]),
        add_help=False,
        usage='%(prog)s [-h] [-f XBEL] [-l NUM] [-o CMD] [-r] [--clear]')
    parser.add_argument('-h', '--help', action='store_true')
    parser.add_argument('-f', dest='xbel')
    parser.add_argument('-l', dest='limit', type=int)
    parser.add_argument('-o', dest='override')
    parser.add_argument('-r', dest='reverse', action='store_true')
    parser.add_argument('--clear', action='store_true')
    args = parser.parse_args(argv)

    if args.help:
        print('''Usage: %s [-h] [-f XBEL] [-l NUM] [-o CMD] [-r] [--clear]
Where: -h       (help) Show this message and exit
       -f       (file) Specify the path to a 'recently-used.xbel' file, omit in order to auto-detect
       -l      (limit) Include up to NUM items in the menu
       -o   (open-command) Open files using CMD, by default files will be opened in their original application
       -r    (reverse) Put the most-recently used items at the top of the menu
       --clear        Empty the recently-used.xbel file (compatibility option)''' % os.path.basename(sys.argv[0]))
        return 0

    xbel_path = detect_xbel_path(args.xbel)
    if args.clear:
        if not xbel_path:
            print('recent.py: cannot find a recently-used.xbel file', file=sys.stderr)
            return 1
        try:
            with open(xbel_path, 'w', encoding='utf-8') as handle:
                handle.write(EMPTY_XBEL)
        except OSError as exc:
            print('recent.py: cannot clear %s: %s' % (xbel_path, exc), file=sys.stderr)
            return 1
        return 0

    menu = ET.Element('openbox_pipe_menu')
    if xbel_path:
        if args.xbel and not os.access(xbel_path, os.R_OK):
            print("Warning: User-specified XBEL file doesn't exist: %s" % xbel_path, file=sys.stderr)
        add_clear_item(menu, xbel_path)
        add_items_from_xbel(menu, xbel_path, args.reverse, args.limit, args.override)
    else:
        add_empty_message(menu)

    ET.indent(menu, space='  ')
    print(ET.tostring(menu, encoding='unicode'))
    return 0


if __name__ == '__main__':
    sys.exit(main())
