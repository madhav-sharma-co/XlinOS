#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks step X6b inside the base: the font is found and xlin-desktop starts with XlinOS's settings, using a
# screen that exists only in memory. The real screen is tried by boot-screen.py.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chmod 700 "$work"
fail() { cat "$work/log" >&2 2>/dev/null || true; echo "X6B TEST: FAIL ($1)" >&2; exit 1; }
fc-match "DejaVu Sans" | grep -q DejaVuSans || fail "the font is not found"
xlin-desktop --version | grep -q '^xlin-desktop ' || fail "the version line"
status=0
HOME="$work" XDG_RUNTIME_DIR="$work" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
  timeout 5 xlin-desktop -V -s "touch '$work/started'" >"$work/log" 2>&1 || status=$?
[ "$status" = 124 ] && [ -e "$work/started" ] || fail "it did not keep running, status $status"
grep -q 'read environment file /etc/xdg/xlin-desktop/environment' "$work/log" || fail "the settings were not read"
echo "X6B TEST: xlin-desktop runs with XlinOS's settings"
