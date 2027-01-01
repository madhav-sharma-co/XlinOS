#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks the step X6a libraries by building the small example compositor that comes with wlroots and running it
# with a screen that exists only in memory. No display, no GPU and no root are needed.
#   test-x6a.sh TINYWL.C
set -euo pipefail
tinywl=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-protocol.h"
read -ra flags < <(pkg-config --cflags --libs wlroots-0.20 wayland-server xkbcommon)
gcc -DWLR_USE_UNSTABLE -I"$work" -o "$work/tinywl" "$tinywl" "${flags[@]}"
mkdir -m 700 "$work/run"
status=0
XDG_RUNTIME_DIR="$work/run" WLR_BACKENDS=headless WLR_HEADLESS_OUTPUTS=1 WLR_RENDERER=pixman \
  timeout 5 "$work/tinywl" -s "echo \"\$WAYLAND_DISPLAY\" >'$work/started'" >"$work/log" 2>&1 || status=$?
# 124: it was still running when the time ran out, which is what a working compositor does
if [ "$status" != 124 ] || [ ! -s "$work/started" ]; then
  cat "$work/log" >&2
  echo "X6A TEST: FAIL (status $status)" >&2
  exit 1
fi
echo "X6A TEST: a compositor ran on $(cat "$work/started") with a screen in memory"
