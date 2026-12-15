#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the X3c disk image like a real machine: QEMU + OVMF (UEFI firmware) -> GRUB -> Xlin kernel -> systemd.
# No kernel is passed to QEMU. A flag file on the EFI system partition turns on the in-image self-test.
# Usage: boot-x3c.sh DISK_IMAGE SERIAL_LOG
set -uo pipefail
disk=${1:?disk image}; log=${2:?serial log}
code=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd 2>/dev/null | head -n1)
vars=$(ls /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/OVMF/OVMF_VARS.fd 2>/dev/null | head -n1)
[ -n "$code" ] && [ -n "$vars" ] || { echo "OVMF not installed" >&2; exit 2; }
run="$disk.run"; cp --sparse=always "$disk" "$run"; cp "$vars" "$log.vars"
: > "$log.flag"; mcopy -i "$run@@$((2048 * 512))" "$log.flag" ::/xlinos.selftest || { echo "cannot write the flag file to the EFI system partition" >&2; exit 2; }
accel=tcg; [ -w /dev/kvm ] && accel=kvm
echo "QEMU acceleration: $accel"
timeout 1800 qemu-system-x86_64 -machine q35,accel=$accel -cpu max -smp 2 -m 4096 -no-reboot \
  -drive if=pflash,format=raw,readonly=on,file="$code" -drive if=pflash,format=raw,file="$log.vars" \
  -drive if=none,id=d0,file="$run",format=raw -device virtio-blk-pci,drive=d0 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 -device virtio-rng-pci -nographic >"$log" 2>&1
echo "QEMU exit status: $?"
rm -f "$run"
grep -aE 'XLINOS-X3B3:' "$log" | sed 's/^.*XLINOS-X3B3:/XLINOS-X3B3:/' || true
if grep -aq 'XLINOS-X3B3: DONE failures=0' "$log" && grep -aq 'XLINOS-X3B3: PASS booted through UEFI' "$log"; then
  echo "PASS: the disk booted through UEFI and GRUB and the self-test reported zero failures"; exit 0; fi
echo "FAIL: no successful self-test result; last 80 lines of the serial log:" >&2; tail -n 80 "$log" >&2; exit 1
