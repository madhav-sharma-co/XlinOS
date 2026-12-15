<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# XlinOS live test image (Dell Latitude 7390)

A bootable, terminal-only live ISO to test the Xlin kernel on real hardware. **It is a test image, not a release.** It runs from RAM, installs nothing and is never published; CI keeps it as a private artifact.

## What is in it

| Part | Source |
|---|---|
| Kernel and modules | Xlin package pinned in `kernel/xlin-pin.env` (exact Xlin commit, verified against the package's own `SHA256SUMS`) |
| Userspace | Arch Linux packages listed in `profiles/x86_64/packages.txt` (`pacstrap`), including `linux-firmware`, `iwd`, `bluez`, `alsa-utils` |
| Boot | UEFI, systemd-boot, an archiso-style initramfs, squashfs + overlay root in RAM |
| Tools | `xlin` (the Xlin CLI, read-only system management; run `xlin` for the manual), `xlinos-hwreport` (collects what the kernel found), `iwctl`, `bluetoothctl`, `alsamixer`, `brightnessctl`, `acpi` |

No Arch kernel package is installed. The module signing key is different for every Xlin build, so the modules always come from the same package as the kernel.

## What CI proves, and what it does not

CI (`live-iso.yml`) builds the ISO in an Arch container and boots a self-test copy in QEMU + OVMF: systemd-boot, kernel, initramfs, squashfs, overlay root, no failed units, firmware files and signed modules present, and the Xlin CLI (`xlin` prints its manual, `xlin system info` sees the Xlin kernel, `xlin doctor --json` exits 0 with valid JSON and no `error` checks). The `xlin` binary is built in the same workflow with the pinned Rust toolchain and installed to `/usr/bin/xlin`; its manual text and the MIT / Apache-2.0 licence texts are under `/usr/share/doc/xlin` and `/usr/share/licenses/xlin`. The self-test also exercises SUS and SUR (Stage 3): it creates throwaway test accounts and credentials, checks the prompt, denials, wrong passwords, journal entries, separation of the two levels, session expiry and spoofing, and brute-force lockout, then removes them. The helper `xlin-privd` is installed to `/usr/lib/xlin/xlin-privd` and started by the systemd socket `xlin-privd.socket`; the PAM services are `/etc/pam.d/xlin-sus` and `xlin-sur`. The image ships no real SUS or SUR credentials. The self-test copy differs from the real ISO only by two kernel command-line words (`console=ttyS0`, `xlinos.selftest`).

It does **not** test Wi-Fi, Bluetooth, sound, touchpad, backlight, suspend, battery or graphics: a VM has none of that hardware. Those are tested only on the laptop.

## Running it on the laptop

1. Download the `xlinos-live-iso` artifact of the latest green run of the *Live ISO* workflow; check `sha256sum -c xlinos-live-x86_64.iso.sha256`.
2. Write it to a USB stick (all data on the stick is lost): `sudo dd if=xlinos-live-x86_64.iso of=/dev/sdX bs=4M status=progress conv=fsync`.
3. Boot the Latitude from the stick (F12 boot menu). Secure Boot is not supported yet: turn it off for the test. If the screen stays black, use the *nomodeset* entry.
4. Log in (automatic, as root). Try Wi-Fi, Bluetooth, sound, keyboard/touchpad, backlight keys, battery, lid/suspend.
5. Run `xlinos-hwreport /path/to/another-usb-mount` (or just `xlinos-hwreport`, then copy `/root/xlinos-hwreport-*.txt`) and send the file back. It tells us which chips you have and which drivers or firmware are missing.

## Limits

- The kernel pin is the published Xlin v1.0.0 release package, checked by SHA-256 (the package is unsigned). It no longer expires. Whether this release contains the Latitude 7390 drivers is not checked here; no hardware test has been run.
- Root has no password in the live image. Do not connect it to untrusted networks for long.
- GPU, datacentre and similar firmware is removed from the image to keep it small.

## xpm in the image (Stage 4)

The image carries `xpm`, the Xlin package manager, built in the image workflow from the pinned source in the `Axion-Co/XLIN` repository (commit in `pins/xpm.env`; the build refuses any other commit). It is installed next to Arch's own `pacman`, which the live image still uses to be built, and does not replace it. The self-test checks that `xpm`, `xpm-conf`, `xpm-key` and `xpm-build` run, that the libraries resolve, that the default configuration is read, and that a junk package file is refused. There is no real XlinOS keyring, signing process or package repository yet, so nothing can be installed with it from the image. The signed-package test (unsigned, tampered and wrong-key packages refused) runs in `Axion-Co/XLIN` CI, not in this image.
