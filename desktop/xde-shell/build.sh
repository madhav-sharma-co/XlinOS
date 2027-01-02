#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles xde-shell. The layer-shell protocol description comes with the window manager's source.
#   build.sh LAYER_SHELL_XML OUTPUT
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
xml=$1 output=$2
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
wayland-scanner client-header "$xml" "$work/wlr-layer-shell-unstable-v1-client-protocol.h"
wayland-scanner private-code "$xml" "$work/layer-shell.c"
# the layer shell refers to the pop-up windows of xdg-shell
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell.c"
read -ra flags < <(pkg-config --cflags --libs wayland-client pangocairo)
gcc -O2 -Wall -Wextra -I"$work" -o "$output" "$here/xde-shell.c" "$work/layer-shell.c" "$work/xdg-shell.c" "${flags[@]}"
