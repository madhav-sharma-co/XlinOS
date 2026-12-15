#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the X3b-3 image in QEMU + OVMF with the pinned Xlin kernel and require the in-image self-test to pass.
# Usage: boot-x3b3.sh KERNEL_PKG_DIR IMAGE SERIAL_LOG
set -uo pipefail
pkg=${1:?kernel package dir}; img=${2:?image}; log=${3:?serial log}
[ -x "$pkg/xlin-run" ] || { echo "$pkg/xlin-run missing" >&2; exit 2; }
accel=tcg; [ -w /dev/kvm ] && accel=kvm
echo "QEMU acceleration: $accel"
# Work on a copy: the guest writes to its root file system (machine id, journal).
cp --sparse=always "$img" "$img.run"
"$pkg/xlin-run" --package "$pkg" --no-initramfs --disk "$img.run" --root /dev/vda --rootfstype ext4 \
  --net --memory 4096 --smp 2 --accel "$accel" --timeout 1500 \
  --append "init=/usr/lib/systemd/systemd xlinos.selftest systemd.show_status=1 systemd.journald.forward_to_console=0" \
  >"$log" 2>&1
echo "xlin-run exit status: $?"
rm -f "$img.run"
grep -E 'XLINOS-X3B3:' "$log" | sed 's/^.*XLINOS-X3B3:/XLINOS-X3B3:/' || true
if grep -q 'XLINOS-X3B3: DONE failures=0' "$log"; then echo "PASS: the image booted and the self-test reported zero failures"; exit 0; fi
echo "FAIL: no successful self-test result; last 80 lines of the serial log:" >&2; tail -n 80 "$log" >&2; exit 1
