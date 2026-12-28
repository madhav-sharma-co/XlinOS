<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# XlinOS installer: design (draft, 2026-12-23)

Status: built and tested in virtual machines (see "Built so far"); no real computer yet. Scope: the source-built base (X3/X4), not the Arch-based live ISO.

## What it does
`xlin-install` runs from a live environment, writes XlinOS to a chosen disk, and leaves the machine ready for the existing first-boot setup (X4c).

1. **Choose a disk.** Lists disks, refuses the disk it booted from, shows model and size, and requires the user to type the device name to confirm erasing it. No automatic "use the whole disk" without that confirmation.
2. **Partition.** GPT: EFI system partition (FAT32, 512 MiB) and an ext4 root filling the rest. Same layout the X3c image test already boots.
3. **Fresh identifiers.** The test images use fixed partition and file-system UUIDs. The installer generates random ones per install and writes them into `/etc/fstab` and the GRUB configuration. Fixed UUIDs would make two installed disks collide.
4. **Install the system.** Unpack the verified base root file system archive, kernel modules and the pinned Xlin kernel (SHA-256 checked against `kernel/xlin-pin.env`) onto the new partitions. Nothing is downloaded without a checksum.
5. **Boot loader.** Standalone GRUB at the removable path `EFI/BOOT/BOOTX64.EFI` (works on any UEFI machine) and, when the firmware allows, a boot menu entry. If the entry cannot be written, the removable path still boots.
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
- `base/installer/xlin-install-disk` (steps 1 to 3 above): lists disks (refuses the boot disk and mounted disks), shows the plan, needs the typed device name, then makes the GPT, the FAT32 ESP and the ext4 root with random identifiers and writes them as JSON. The CI test (`base/installer/test-install-disk.sh`, workflow "Installer disk step") runs it on a sparse image file and checks refusals, identifiers, file systems and fsck. Block devices are exercised by the USB installer test below (an NVMe disk in QEMU).
- `base/installer/xlin-install-system` (steps 4 to 6): mounts the partitions, unpacks the base archive (`base/build-x5-archive.sh`), installs the pinned kernel and its modules, writes `/etc/fstab`, the host name and the GRUB configuration with this disk's own identifiers, runs `depmod` and builds GRUB inside the new system, and places it at `EFI/BOOT/BOOTX64.EFI`. It creates no account. CI job "install" (workflow Base X3) installs onto an empty 6 GiB image with both steps and then runs the same first-boot and login driver as X4c on that disk, in QEMU with OVMF. The boot menu entry is a separate step, described below.
- **Recovery key (S6, option A, decided 2026-12-23):** `base/image/xlin-recover` (installed by `base/build-x4d.sh`). The installer runs `xlin-recover --init` inside the new system: it makes a 130-bit key (26 characters, shown as `XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-X`), stores only a salted scrypt hash in `/etc/xlinos/recovery.hash` (root only, mode 0600) and shows the key once at the end of the install. The GRUB entry "XlinOS recovery" boots `xlinos-recovery.target`: no login prompt and no shell, only the key prompt, then a new SUR password, then a NEW key (the old one stops working; the hash is replaced only after the new key was shown and acknowledged). Wrong keys are logged and slowed (3 s each, 5 tries, then restart). Every attempt and success is written to the journal and `/var/lib/xlinos/recovery.log`, never the key or a password. The CI job tests: wrong and malformed keys refused, right key accepted, short and mismatching passwords refused, new key shown, old SUR password dead and new one works, old key refused afterwards, log has no secrets. Limits: VM only; the GRUB menu is not password-protected (anyone at the console can pick the entry, but needs the key); nobody can stop a person with the machine from editing the kernel line or reading the unencrypted disk until the kernel supports encryption.
- **Consoles on the installed system:** the screen is the main console (`console=ttyS0,115200 console=tty0`), so the first-boot setup and the recovery appear on a normal computer's screen; the serial port also gets kernel messages and a login prompt. `xlin-install-system --serial-console` puts the serial port first for headless machines and VM tests. (Until 2026-12-26 the serial port was always first, which would have hidden the setup on a laptop without a serial port; the VM tests used only the serial port and did not show it.) Both boot entries use `rootwait`, and the boot menu waits 3 seconds. CI checks the default with `base/scripts/boot-screen.py`: the setup is typed on the virtual PS/2 keyboard, and the serial port then shows that the login prompt appeared only afterwards and that the typed passwords work. What is drawn on the screen is not read, only that it changes; a real laptop is still untested.
- **Boot menu entry (step 5):** `base/installer/xlin-boot-entry` writes a `Boot####` variable for `EFI/XlinOS/grubx64.efi` and puts it first in `BootOrder`, directly through `efivarfs`, so no `efibootmgr`, `efivar` or `popt` is needed. Other entries are not changed; only older `XlinOS` entries whose partition is gone are removed. If it fails the installer says so, and the removable path still boots. Tested against a stand-in variable directory (`base/installer/test-boot-entry.py`) and with OVMF in the USB test, where the entry is started with the stick still plugged in. Real firmware differs between makers and is untested.
- **USB installer stick:** `base/build-x4e.sh` builds dosfstools 4.2 (`mkfs.fat`, checksum checked) into the base and installs the installer programs. `base/build-usb-image.sh` makes the stick image: the same two installer steps with `--media`, which also put the base archive and the kernel package on the stick and give it a GRUB menu that starts `xlinos-install.target` (no login prompt, no shell). The program there, `base/installer/xlin-install`, lists the disks (the stick itself is not offered), asks which disk and the computer name, has the disk name typed before erasing it, installs, shows the recovery key, waits for the word SAVED and powers off. No network is used. CI (`base/scripts/boot-usb.py`, QEMU + OVMF) boots the image as a USB disk next to a blank NVMe disk: the on-screen installer reads the virtual keyboard; a full install over the serial entry, with the refusals; the NVMe disk alone then starts the first-boot setup, and its recovery console accepts the key that was shown. The CI run keeps the image as the artifact `xlinos-installer-usb` for 14 days. It is not signed and not a release.

## Trying it on a real computer (nobody has yet)
Everything above was tested in virtual machines only. Installing **erases the whole chosen disk**: back up first, or use a computer you can wipe.

1. Download the artifact `xlinos-installer-usb` from the latest green run of the workflow "Base X3" and unzip it.
2. Check it and write it to a USB stick of 8 GB or more, which is erased (find the stick's name with `lsblk`; a wrong name destroys that disk):
   `sha256sum -c xlinos-installer.img.zst.sha256`, then `zstd -dc xlinos-installer.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress`.
3. In the firmware (BIOS) setup turn **Secure Boot off**. On Dell laptops set the storage (SATA) mode to **AHCI**, not "RAID On", or the disk may not be seen (a Windows already installed may then not start).
4. Start from the stick (on Dell: F12 at power-on, choose the USB stick under UEFI).
5. Choose the disk, name the computer, write the recovery key on paper, remove the stick after power-off and start again.

Limits: US keyboard layout only; Wi-Fi works only with the Intel cards listed in `base/README.md` and is untested on real hardware; no desktop.
