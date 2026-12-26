<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# XlinOS installer: design (draft, 2026-12-23)

Status: design only, nothing built. Scope: the source-built base (X3/X4), not the Arch-based live ISO.

## What it does
`xlin-install` runs from a live environment, writes XlinOS to a chosen disk, and leaves the machine ready for the existing first-boot setup (X4c).

1. **Choose a disk.** Lists disks, refuses the disk it booted from, shows model and size, and requires the user to type the device name to confirm erasing it. No automatic "use the whole disk" without that confirmation.
2. **Partition.** GPT: EFI system partition (FAT32, 512 MiB) and an ext4 root filling the rest. Same layout the X3c image test already boots.
3. **Fresh identifiers.** The test images use fixed partition and file-system UUIDs. The installer generates random ones per install and writes them into `/etc/fstab` and the GRUB configuration. Fixed UUIDs would make two installed disks collide.
4. **Install the system.** Unpack the verified base root file system archive, kernel modules and the pinned Xlin kernel (SHA-256 checked against `kernel/xlin-pin.env`) onto the new partitions. Nothing is downloaded without a checksum.
5. **Boot loader.** Standalone GRUB at the removable path `EFI/BOOT/BOOTX64.EFI` (works on any UEFI machine) and, when the firmware allows, a boot entry with `efibootmgr`. If the entry cannot be written, the removable path still boots.
6. **Hostname and locale.** Asked once; sensible defaults.
7. **Accounts.** Stays in first-boot setup (X4c): `sur`, then the first administrator. The installer never sees or stores a password.
8. **Recovery key** (see decision below).

## Rules
- Destructive steps happen only after the typed confirmation, and the installer prints the exact plan first.
- Failure at any step stops; a half-installed disk is reported as unusable, never "mostly done".
- No network needed beyond getting the install archive; every input is checked by SHA-256.
- Tested first in QEMU on an empty virtual disk (CI), same as X3c. Real hardware is the user's test.

## Decision needed (S6): recovery of a lost SUR password
Requirement from the user: a printed recovery key at install. Options:

- **A. Recovery key as a second SUR credential (recommended).** The installer generates a random key (about 128 bits, shown as groups of letters and digits), shows it once, and stores only a slow salted hash on the disk. It can reset the SUR password from the recovery console at boot. The key is single-use: using it forces a new key. Cost: anyone with the printed key and physical console access gets SUR, so it must be kept like a safe key.
- **B. Offline reset only.** No key; the owner boots another system and resets the password by hand. No stored secret, but no guarantee the owner can do it, and the disk is unencrypted anyway.

Without disk encryption (the kernel has none today), someone with physical access can already read the disk, so option A adds little exposure beyond that, and it keeps the `sur` account recoverable. A must also log its use in the journal.

## Not covered yet
Disk encryption (needs kernel support), Secure Boot, dual boot with other systems, partition choices beyond the default layout, update mechanism.

## Built so far
- `base/installer/xlin-install-disk` (steps 1 to 3 above): lists disks (refuses the boot disk and mounted disks), shows the plan, needs the typed device name, then makes the GPT, the FAT32 ESP and the ext4 root with random identifiers and writes them as JSON. The CI test (`base/installer/test-install-disk.sh`, workflow "Installer disk step") runs it on a sparse image file and checks refusals, identifiers, file systems and fsck. Block devices use the same logic but were not exercised in CI. Nothing is installed onto the new file systems yet.
- `base/installer/xlin-install-system` (steps 4 to 6): mounts the partitions, unpacks the base archive (`base/build-x5-archive.sh`), installs the pinned kernel and its modules, writes `/etc/fstab`, the host name and the GRUB configuration with this disk's own identifiers, runs `depmod` and builds GRUB inside the new system, and places it at `EFI/BOOT/BOOTX64.EFI`. It creates no account. CI job "install" (workflow Base X3) installs onto an empty 6 GiB image with both steps and then runs the same first-boot and login driver as X4c on that disk, in QEMU with OVMF. No firmware boot entry (`efibootmgr`) is written yet.
- **Recovery key (S6, option A, decided 2026-12-23):** `base/image/xlin-recover` (installed by `base/build-x4d.sh`). The installer runs `xlin-recover --init` inside the new system: it makes a 130-bit key (26 characters, shown as `XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-X`), stores only a salted scrypt hash in `/etc/xlinos/recovery.hash` (root only, mode 0600) and shows the key once at the end of the install. The GRUB entry "XlinOS recovery" boots `xlinos-recovery.target`: no login prompt and no shell, only the key prompt, then a new SUR password, then a NEW key (the old one stops working; the hash is replaced only after the new key was shown and acknowledged). Wrong keys are logged and slowed (3 s each, 5 tries, then restart). Every attempt and success is written to the journal and `/var/lib/xlinos/recovery.log`, never the key or a password. The CI job tests: wrong and malformed keys refused, right key accepted, short and mismatching passwords refused, new key shown, old SUR password dead and new one works, old key refused afterwards, log has no secrets. Limits: VM only; the GRUB menu is not password-protected (anyone at the console can pick the entry, but needs the key); nobody can stop a person with the machine from editing the kernel line or reading the unencrypted disk until the kernel supports encryption.
- **Consoles on the installed system:** the screen is the main console (`console=ttyS0,115200 console=tty0`), so the first-boot setup and the recovery appear on a normal computer's screen; the serial port also gets kernel messages and a login prompt. `xlin-install-system --serial-console` puts the serial port first for headless machines and VM tests. (Until 2026-12-26 the serial port was always first, which would have hidden the setup on a laptop without a serial port; the VM tests used only the serial port and did not show it.) Both boot entries use `rootwait`, and the boot menu waits 3 seconds. CI checks the default with `base/scripts/boot-screen.py`: the setup is typed on the virtual PS/2 keyboard, and the serial port then shows that the login prompt appeared only afterwards and that the typed passwords work. What is drawn on the screen is not read, only that it changes; a real laptop is still untested.
