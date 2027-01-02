#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks step X6b inside the base: the font is found and xde starts with XlinOS's settings, using a
# screen that exists only in memory. The real screen is tried by boot-screen.py.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chmod 700 "$work"
fail() { cat "$work/log" >&2 2>/dev/null || true; echo "X6B TEST: FAIL ($1)" >&2; exit 1; }
fc-match "DejaVu Sans" | grep -q DejaVuSans || fail "the font is not found"
xde --version | grep -q '^xde ' || fail "the version line"
status=0
HOME="$work" XDG_RUNTIME_DIR="$work" WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 \
  timeout 5 xde -V -s "touch '$work/started'" >"$work/log" 2>&1 || status=$?
[ "$status" = 124 ] && [ -e "$work/started" ] || fail "it did not keep running, status $status"
grep -q 'read environment file /etc/xdg/xde/environment' "$work/log" || fail "the settings were not read"
grep -q 'read environment file' "$work/log" || fail "no settings"
xde-shell --version | grep -q '^xde-shell ' || fail "the wallpaper and status bar program"
echo "X6B TEST: xde runs with XlinOS's settings"
