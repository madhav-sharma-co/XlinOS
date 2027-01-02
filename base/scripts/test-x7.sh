#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Checks of the graphics drivers, inside the build chroot:  test-x7.sh EGL_TEST_SOURCE
set -euo pipefail
for f in /usr/lib/libEGL.so /usr/lib/libgbm.so /usr/lib/libGL.so /usr/lib/libGLESv2.so; do
  [ -e "$f" ] || { echo "missing: $f" >&2; exit 1; }
done
for driver in iris virtio_gpu swrast; do
  [ -e "/usr/lib/dri/${driver}_dri.so" ] || { echo "missing driver: $driver" >&2; ls /usr/lib/dri >&2; exit 1; }
done
# nothing that was built may miss a library
broken=$(for f in /usr/lib/libEGL.so /usr/lib/libgbm.so /usr/lib/libGL.so /usr/lib/libgallium*.so /usr/lib/dri/*.so \
           /usr/lib/gbm/*.so; do [ -e "$f" ] && ldd "$f" | grep 'not found' | sed "s|^|$f:|"; done || true)
[ -z "$broken" ] || { echo "$broken" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# shellcheck disable=SC2046  # pkg-config gives separate words
gcc -O2 -Wall -Wextra "$1" -o "$work/egl-test" $(pkg-config --cflags --libs egl glesv2)
out=$(LIBGL_ALWAYS_SOFTWARE=1 "$work/egl-test")
echo "$out"
grep -q 'renderer: llvmpipe' <<<"$out"
echo "X7: graphics drivers draw without a graphics card (llvmpipe)"
