#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the self-test ISO with QEMU + OVMF (UEFI: systemd-boot -> Xlin kernel -> initramfs -> squashfs) and require
# the in-image self-test to report zero failures. Usage: boot-live-iso.sh ISO LOGFILE
set -uo pipefail
iso=${1:?iso}; log=${2:?log file}
code=$(ls /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd 2>/dev/null | head -n1)
vars=$(ls /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/OVMF/OVMF_VARS.fd 2>/dev/null | head -n1)
[ -n "$code" ] && [ -n "$vars" ] || { echo "OVMF not installed" >&2; exit 2; }
cp "$vars" "$log.vars"
accel=tcg; [ -w /dev/kvm ] && accel=kvm
echo "QEMU acceleration: $accel"
timeout 1500 qemu-system-x86_64 -machine q35,accel=$accel -cpu max -smp 2 -m 3072 \
	-drive if=pflash,format=raw,readonly=on,file="$code" -drive if=pflash,format=raw,file="$log.vars" \
	-drive file="$iso",media=cdrom,readonly=on -display none -serial file:"$log" -no-reboot
echo "QEMU exit status: $?"
grep -E 'XLINOS-SELFTEST' "$log" || true
if grep -q 'XLINOS-SELFTEST: DONE failures=0' "$log"; then echo "PASS: live image booted via UEFI and the self-test passed"; exit 0; fi
echo "FAIL: the self-test did not report success; last 60 lines of the serial log:" >&2; tail -n 60 "$log" >&2; exit 1
