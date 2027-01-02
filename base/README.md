<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# XlinOS base (source-built userspace)

Roadmap Stage 5 builds the XlinOS base system from source with the method of **Linux From Scratch 13.1 (systemd)**. This folder holds the pinned inputs and the build scripts. The work is staged:

| Step | Content | Status |
|---|---|---|
| **X3a** | Pinned LFS sources, cross toolchain (LFS chapter 5) and temporary tools (chapter 6), built in CI | Implemented in this folder; CI result is reported in the pull request |
| **X3b-1** | LFS chapter 7 (chroot, additional temporary tools) and chapter 8 up to and including the final GCC, built in CI inside a chroot of the X3a result | Merged (PR #18) |
| **X3b-2** | rest of chapter 8 (Ncurses … Util-linux, E2fsprogs, systemd, D-Bus, Python, OpenSSL, GRUB), stripping, clean-up | Merged (PR #19) |
| **X3b-3** | Xlin kernel modules + small system configuration, ext4 root image, boot in QEMU + OVMF with the pinned Xlin kernel, glibc 2.44 on kernel 6.18 check (open item U8) | Merged (PR #20) |
| **X3c** | GPT disk image: EFI system partition with GRUB (x86_64-efi, standalone) + ext4 root; boots through UEFI firmware in QEMU, without handing the kernel to QEMU | Scripts and workflow in this folder; CI result is reported in the pull request |
| **X4a** | Linux-PAM 1.7.4 (BLFS), shadow 4.20.2 rebuilt with PAM, PAM files for login/passwd/su/useradd and others, no empty passwords. Job `x4a` of `base-x3b3.yml`; the x3b3 and x3c boots now use its result | In review |
| **X4b** | `xlin` and `xlin-privd` (release builds from this repository) in the base, with the `xlin-sus`/`xlin-sur` PAM services, the `xlin-privd` socket, tmpfiles and the `xlin-admin` group. Account protection in the helper: `sur` is untouchable, the last administrator cannot be deleted. Jobs `x4b` and the boot jobs of `base-x3b3.yml` | In review |
| **X4c** | The first-boot gate: `xlin-firstboot` (console setup of `sur` and the first administrator with separate SUR, login and SUS passwords) and `xlinos-firstboot.service`; every getty waits for it, so there is no login prompt before the setup is done. End-to-end test in the x3c job (2 boots, serial console) | In review |

X3a to X3b-2 do not produce a bootable system (no kernel). X3b-3 produces a root image that boots in a virtual machine only.

## Layout

| Path | Purpose |
|---|---|
| `upstream/lfs-13.1-systemd.md5sums` | file name and MD5 of every source and patch of the LFS 13.1 systemd book, as published by LFS |
| `upstream/lfs-13.1-systemd.urls` | the download URL of each of those files (LFS `wget-list`, restricted to the systemd set) |
| `x3a-sources.list` | the subset needed by X3a |
| `sources.sha256` | SHA-256 pins (see "Trust" below) |
| `scripts/fetch-sources.sh` | download and verify |
| `scripts/common.sh`, `stages-ch5.sh`, `stages-ch6.sh` | LFS environment and one function per package, following the book |
| `build-x3a.sh` | runs all stages in order; resumable through marker files |
| `scripts/smoke-x3a.sh` | evidence that the result runs (chroot, compile and run C and C++) |
| `x3b1-sources.list`, `build-x3b1.sh` | X3b-1: extra sources; host driver (changes ownership to root, mounts `/dev /proc /sys /run`, enters the chroot) |
| `scripts/chroot-host.sh`, `chroot-common.sh`, `in-chroot-x3b1.sh`, `stages-ch7.sh`, `stages-ch8a.sh`, `stages-ch8b.sh` | host helpers, in-chroot helpers, stage order, one function per package |
| `scripts/smoke-x3b1.sh`, `in-chroot-smoke-x3b1.sh` | evidence that the X3b-1 result works (final gcc, C/C++/pthread programs, python, perl, tools, locale, no `/tools`, root locked) |
| `x3b2-sources.list`, `build-x3b2.sh`, `scripts/in-chroot-x3b2.sh`, `stages-ch8c.sh`, `stages-ch8d.sh` | X3b-2: extra sources, host driver, stage order, one function per package (8.33 Ncurses to 8.82 E2fsprogs), stripping and cleaning up |
| `scripts/smoke-x3b2.sh`, `in-chroot-smoke-x3b2.sh` | evidence that the X3b-2 result works (versions and functions of the new packages, systemd and D-Bus binaries, no `.la` files, no unresolved libraries, root locked) |
| `build-x3b3.sh`, `scripts/boot-x3b3.sh`, `image/` | X3b-3: installs the pinned Xlin kernel's modules and the system configuration, makes the ext4 image (`mke2fs -d`), boots it with `xlin-run` from the kernel package; `image/` holds the self-test service, its script and the U8 C test program |
| `build-x3c.sh`, `scripts/boot-x3c.sh` | X3c: builds the GRUB EFI program in the chroot, the FAT32 EFI system partition, the GPT disk (fixed partition and file system identifiers), and boots it with QEMU + OVMF |
| `build-x4a.sh`, `scripts/in-chroot-x4a.sh`, `scripts/stages-x4a.sh`, `scripts/fetch-extra-sources.sh`, `x4a-extra-sources.txt` | X4a: Linux-PAM and shadow with PAM; sources outside the LFS lists (Linux-PAM, MD5 from BLFS, SHA-256 trust on first use) |
| `build-x4b.sh` | X4b: installs the two binaries and the SUS/SUR files into the X4a result; creates no account |
| `build-x4c.sh`, `image/xlin-firstboot`, `image/xlinos-firstboot.service`, `image/xlinos-firstboot-gate.conf`, `scripts/boot-x4c.py` | X4c: the first-boot setup program, its unit, the getty gate and the end-to-end first-boot test |
| `scripts/check-host.sh` | presence check of the host tools |

The CI workflows are `.github/workflows/base-x3a.yml` and `base-x3b3.yml` (the latter chains X3a, X3b-1, X3b-2 and X3b-3 as cached jobs; `base-x3b1.yml` and `base-x3b2.yml` are kept for manual runs) (X3b-1 first obtains the X3a result from a cache, rebuilding it when its inputs changed). It builds under `/opt/xlinos-lfs` as an unprivileged user (the only root call is the chroot of the smoke test) and uploads `xlinos-x3a-rootfs.tar.zst` as an artifact for 7 days.

## Trust: what is and is not pinned

* LFS publishes **MD5 only**. MD5 detects corruption and a mismatched mirror, not a determined attacker.
* `sources.sha256` holds the SHA-256 of all 88 sources in the X3a, X3b-1 and X3b-2 lists (committed 2026-12-16). They were recorded from upstream, after the LFS MD5 check, by the `base-source-pins.yml` workflow: **trust on first use**, so they detect a later change of a file, not an earlier compromise or a wrong file that also had a matching MD5. A changed file fails the build. `base-source-pins.yml` runs with `XLINOS_REQUIRE_PINNED=1`, so a source added to a list without a pin fails it. A maintainer can still compare the values with another independent source.
* The upstream release signatures (GPG) of the packages are not checked in X3a.

## Deviations from the book

Commands follow the book. Changes are marked `XLINOS:` in the scripts. Current ones:

* the host is the Ubuntu CI runner, prepared as LFS chapter 2 asks (`/bin/sh` is bash, `awk` is gawk);
* the target root is `/opt/xlinos-lfs` instead of `/mnt/lfs`;
* the book's single-line `sed` on `ltmain.sh` (binutils pass 2) fails the build if its line has moved;
* the glibc sanity checks of the book are turned into assertions;
* LFS ships Linux 7.1.8. Only its **userspace API headers** are installed in X3a, because Glibc needs them. XlinOS boots the Xlin 6.18 kernel in X3b; glibc is built with `--enable-kernel=5.10`. Whether glibc 2.44 runs correctly on kernel 6.18 is open item U8 in [MASTER-ARCHITECTURE.md](../docs/MASTER-ARCHITECTURE.md) and is tested in X3b, not here.

## X3b-1 specifics

* **No package test suites are run** (decision by the maintainer: skip them for now; run only the glibc, gcc and binutils suites later). The book calls the glibc, binutils, gmp and mpfr suites critical; this is a deliberate reduction of evidence. Tcl, Expect and DejaGNU (8.17 to 8.19) exist only for test suites and are skipped; no `tester` user is created.
* Only the `C.UTF-8` and `en_US` locales are generated, and the time zone defaults to UTC (the book asks the builder to choose).
* **The root account has no password** (the book's `passwd root` step is not done). Passwords and privilege levels belong to the SUS/SUR work, not to this build.
* The optional chapter 7.15 backup archive is not made; CI keeps the packaged result as an artifact instead.
* The `/xlinos-base` helper directory used to run the scripts in the chroot is excluded from the packaged result.

## X3b-2 specifics

* Package test suites are still skipped (same decision as X3b-1).
* **Libffi** is built with `--without-gcc-arch` instead of the book's `--with-gcc-arch=native`, so the result does not depend on the CI runner's CPU and runs on any x86-64 CPU.
* **GRUB** is built for BIOS (`i386-pc`) and 64-bit UEFI (`x86_64-efi`); the 32-bit UEFI build is not made. Making the system bootable with it belongs to X3b-3.
* **Groff** uses the A4 paper size (the book asks the builder to choose; `/etc/papersize` overrides it).
* **Python** is built with the book's `--enable-optimizations` (the build runs its own profile training) and the book's OpenSSL 4 patch; the optional HTML docs are not installed, `/etc/pip.conf` (the book's optional file) is written.
* Texinfo's optional TeX components and the Vim extra spell files are not installed.
* **`/etc/machine-id` is emptied** at the end, after the book's `systemd-machine-id-setup` has run, so that images do not share one machine id; systemd generates it at first boot.
* Stripping resolves the version-dependent library names of the book with patterns and stops if a pattern matches zero or several files; debug symbols of the listed libraries are kept in separate `.dbg` files, as in the book.
* The book's `userdel -r tester` is not needed (no `tester` user).
* The root account stays locked.

## X3b-3 specifics

* The kernel is **not rebuilt** and **not inside the image**: it is the pinned package from `kernel/xlin-pin.env` (the published Xlin v1.0.0 release package, downloaded by `scripts/fetch-kernel-package.sh`), verified by `scripts/verify-kernel-package.sh`. Only its modules (signed; the launcher boots with `module.sig_enforce=1`) are installed into the image, and `depmod` is run. `xlin-run` from the package hands the kernel to QEMU directly (`--no-initramfs --root /dev/vda`), as the kernel's `XLINOS-DEVELOPMENT.md` describes (virtio-blk, virtio-pci and ext4 are built into the kernel).
* **No boot loader and no partition table yet.** The image is a plain ext4 file system. GRUB for BIOS and UEFI is built in X3b-2 but not set up here. Installing a boot loader and a GPT/ESP layout is a later step.
* **Virtual machine only** (QEMU + OVMF, KVM if the runner has it, otherwise TCG). Nothing has run on hardware.
* Configuration from LFS chapter 9, reduced: host name, `/etc/hosts`, `/etc/fstab`, `os-release`, `/etc/shells`, DHCP on `en*`/`eth*` with systemd-networkd, systemd-resolved. No keyboard, console font, locale or time-zone choices beyond the defaults, no login (root stays locked, there is still no user and no password).
* The **self-test** (`xlinos-x3b3-selftest.service`) is installed in this CI image but does nothing unless `xlinos.selftest` is on the kernel command line. It checks the kernel version, PID 1, systemd state, the network address, a few tools, and runs `image/u8-glibc-kernel-test.c`.
* **U8 evidence is limited.** The C program exercises 13 kernel interfaces through glibc (threads/clone3/futex, eventfd, epoll, timerfd, getrandom, memfd_create, copy_file_range, statx, close_range, ...) plus everything systemd needs to boot. It shows these work; it does not prove that glibc 2.44 is compatible with every kernel 6.18 behaviour.

## X4c specifics

* Part 3 of 3 of first-boot accounts. Until the machine has a `sur` account and an administrator, `xlinos-firstboot.service` runs on `/dev/console` and every login prompt (`getty@`, `serial-getty@`, `console-getty`, `container-getty@`) waits for it (`Requires=` and `After=` through drop-ins). A unit skipped because the setup is already done counts as satisfied. The setup program only exits with status 0 when it is complete; it ignores Ctrl-C and keeps asking, and on any error it stays closed rather than opening a login.
* It asks for the SUR password, the administrator's name, the administrator's login password and the SUS password (each twice, typed hidden, at least 8 characters, all three different). The accounts `sur`, `NAME` (member of `xlin-admin`) and `sus-NAME` are created in one step and removed again if a step fails; passwords go to `chpasswd` over standard input only. The root account stays locked. A state with `sur` but no administrator (or the reverse) is treated as damaged and keeps the gate closed.
* CI boot self-test boots (kernel command line `xlinos.selftest`) skip the setup, because they create their own throwaway accounts. The real first boot is tested by `scripts/boot-x4c.py` in the x3c job: boot 1 on a fresh disk (setup appears, no login prompt before it ends, bad names and passwords refused, accounts created, root and a wrong password refused at the real login, the administrator logs in, SUS and SUR sessions work, SUR reboot), boot 2 on the same disk (no setup, login works). Passwords are random, typed over the serial console and removed from the saved transcript.
* Not done: the installer (it should create `sur` before first boot; until then the first-boot setup does), recovery of a forgotten SUR password (S6), a graphical setup, localisation, hardware test.


## X4b specifics

* Part 2 of 3 (X4c, the first-boot gate, is next). The binaries are built by CI on Ubuntu 24.04 (`cargo build --release --locked`) and run on the base's newer glibc; `build-x4b.sh` checks that every library they need exists in the base (`libpam.so.0` comes from X4a).
* No account is created in the base: the `sur` account and the first administrator are made by the installer and the first-boot setup (X4c). The boot self-test creates throwaway accounts with random passwords (stored only in memory, passed over standard input) and removes them.
* The self-test is the Stage 3 test of the live image adapted to the base (no `jq`, no `runuser`: a small Python wrapper drops privileges), plus the new rules (the CLI rejects the names `sur` and `sus-*` with exit 2 before anything reaches the helper, and the helper refuses them again, unit-tested): `sur` cannot be deleted or locked even in a SUR session, `sus-NAME` accounts cannot be deleted directly, deleting an administrator removes its credential account, the last administrator cannot be deleted.
* Limits: a VM boot test only; SUS/SUR still use the Stage 3 model (15 minute sessions, faillock 5 and 3); recovery of the `sur` password (S6) and audit retention (S5) are not done.


## X4a specifics

* Part 1 of 3 on the way to first-boot accounts (X4a PAM, X4b `xlin` and `xlin-privd` in the base with the SUS/SUR PAM services, X4c the first-boot gate). Account rules decided by the maintainer: the installer creates the root user (`sur`); a `sus-NAME` admin must be created at first boot before the machine is usable; `sur` can never be deleted or changed to another user, a SUS can.
* Linux-PAM 1.7.4 follows BLFS (meson, `-D docs=disabled`). **Deviation:** BLFS says `rm -rf /usr/lib/systemd` after the install; on a systemd system that would delete systemd, so only `pam_namespace.service` is removed and the step checks that `/usr/lib/systemd/systemd` still exists.
* Shadow is rebuilt from the same 4.20.2 source as LFS 8.30 (already pinned) with `--with-libpam`; BLFS names 4.20.4 but nothing in this build needs it. `login` and `passwd` must link `libpam`, or the build fails.
* No `nullok` in any PAM file: an account with an empty password cannot log in. `/etc/pam.d/other` denies programs without their own file. The root account stays locked.
* The CI image self-test checks PAM through `libpam` (right password accepted, wrong, empty and locked refused, unknown service refused, root refused) with a throwaway account whose random password is passed over standard input and never printed.
* Not done: package test suites, faillock policy (X4b), the Linux-PAM SHA-256 pin (trust on first use until a maintainer pins the value CI lists).


## X3c specifics

* **Layout:** GPT, partition 1 = EFI system partition (128 MiB FAT32, `EF00`), partition 2 = ext4 root. The kernel and its config are in `/boot` of the root partition; the EFI partition holds only `EFI/BOOT/BOOTX64.EFI`.
* **Boot chain:** UEFI firmware (OVMF in the test) loads GRUB from the removable-media path, GRUB finds the root file system by its UUID and loads the pinned Xlin kernel with `root=PARTUUID=...`, no initramfs (virtio-blk, ext4 are built into the kernel), then systemd. The GRUB program is made with `grub-mkstandalone` from the GRUB 2.14 built in X3b-2; its configuration is embedded.
* **Not done:** no firmware boot entry is created (so no `grub-install` / `efibootmgr` path yet), no Secure Boot, no initramfs (not needed: NVMe/SATA/USB/ext4 are built into the kernel; but no root on eMMC/SD, LVM or encrypted, because the kernel has no device-mapper or crypto-target support; see ROADMAP M3), no kernel update mechanism, no installer, no first user and no login (root stays locked; the credential design S9 is still open). Real hardware has not been tried. The boot test uses QEMU with software emulation if the runner has no KVM.
* The partition and file system identifiers in `build-x3c.sh` are fixed constants for reproducibility. They are not secrets and must not be reused as a machine identity.
* The test enables the in-image self-test by a flag file (`xlinos.selftest`) on the EFI partition, which GRUB turns into a kernel option; without it the image just boots.

## X4f specifics (downloading over HTTPS)

* `base/build-x4f.sh` installs the Mozilla root certificates (`certdata.txt` of NSS 3.135) as `/etc/ssl/certs/ca-certificates.crt`, also reachable as `/etc/ssl/cert.pem` (so OpenSSL and Python use it), and builds libpsl 0.23.3, nghttp2 1.70.0 and curl 8.21.0. Every source is pinned by SHA-256.
* Third-party licences: certificate list MPL-2.0, libpsl and nghttp2 MIT, curl under the curl licence.
* The CI test on the installed disk checks DHCP, a name lookup, an HTTPS download over HTTP/2 and the refusal of an untrusted certificate (QEMU user-mode network).
* Limits: certificates change only when XlinOS is rebuilt (there is no updater yet); Mozilla's "distrust after" dates are not applied; libpsl has no run-time IDN conversion.

## X4g specifics (Wi-Fi)

* `base/build-x4g.sh` builds iwd 3.10 (with its bundled ell), installs Intel firmware for the 3168, 7265D, 8260, 8265, 9000/9260 and AX200 cards, and the wireless regulatory database (wireless-regdb 2026.02.04). All from Ubuntu's package archive, pinned by SHA-256. systemd-networkd gets the address; a cable is preferred over Wi-Fi.
* **The Intel firmware is closed source.** It is redistributable in binary form under `LICENCE.iwlwifi_firmware`, installed with it. iwd is LGPL-2.1-or-later, wireless-regdb ISC.
* Administrators (group `xlin-admin`) and root may manage Wi-Fi; other accounts may not. Join a network with `iwctl station wlan0 get-networks`, then `iwctl station wlan0 connect NAME`.
* Tested in CI with two simulated radios on the runner's kernel (WPA2 join, wrong password, who may manage), and on the installed disk that the service runs. **The Xlin kernel's Intel driver with a real card is untested.**
* Limits: no TKIP (old WPA networks; the kernel lacks ARC4); no firmware for Qualcomm, Realtek, Broadcom or MediaTek cards or for Intel cards newer than AX200; no Bluetooth setup.

## X4h specifics (everyday tools)

* `base/build-x4h.sh` builds pciutils 3.15.0 (`lspci`, `setpci`), libusb 1.0.30, usbutils 019 (`lsusb`), the hwdata 0.411 name lists, nano 9.2, git 2.55.0 (without its Rust parts) and the OpenSSH 10.5p1 client. All from Ubuntu's package archive, pinned by SHA-256.
* **No SSH server.** `ssh`, `scp`, `sftp`, `ssh-keygen`, `ssh-agent`, `ssh-add` and `ssh-keyscan` are installed; `sshd` is not. Remote login is a separate decision.
* Tested in CI on the installed disk: `xlin file` with `sur` (including editing in nano), hardware listed with names, a git commit and a read over HTTPS, an SSH key and a server's host key. No SSH login was tested (there is no server).

## File permissions

CI builds the base under `/opt`, where the runner's default access list overrode the umask, so earlier builds (up to 2026-12-29) contain thousands of files and directories that **every user could change**, `/etc` among them: any account could take over such a system. **Do not use a USB image built before this fix.** `base/build-x5-archive.sh` now removes that permission and fails if any remains, the workflows remove the access list, and the installed-disk test checks that nothing is writable by everyone.

## X4i specifics (hardening)

* `su` and `login` refuse the credential accounts (`sur`, `sus-NAME`) before asking for a password. Before this, any signed-in user could keep guessing those passwords through `su`, which has no limit, although `xlin` locks them after 3 or 5 wrong tries.
* 5 wrong sign-in passwords (at the login prompt or through `su`) lock an ordinary account for 10 minutes, as for the SUS password. The lock ends by itself, and a restart clears it. The other side of this: anyone signed in can lock another account for 10 minutes by guessing wrong on purpose.
* New home directories are private (0700).
* `/etc/shells` was missing from installed systems; it now lists `sh` and `bash`.
* The computer does not answer LLMNR or multicast DNS, ordinary users cannot read the kernel log, and a program can trace only its own child processes.
* The build fails if a set-user-ID program outside the expected ten, a file capability or a file not owned by root appears (`base/scripts/security-audit.py`).
* **Still open:** the boot menu has no password, and there is no Secure Boot or disk encryption.

## X4j specifics (the package manager)

* `base/build-x4j.sh` builds `xpm` (from the commit in `pins/xpm.env`) with libgpg-error 1.61, libgcrypt 1.12.2, libassuan 3.0.2, libksba 1.8.0, npth 1.8, GnuPG 2.4.9, GPGME 2.1.2, libarchive 3.8.9 and fakeroot 2.1.4, all pinned by SHA-256.
* `/etc/xpm.conf` requires a trusted signature on every package and repository database.
* CI tests the installed `xpm` with the shipped configuration and throwaway keys (`base/scripts/test-xpm.sh`): a signed package installs and is removed; unsigned, altered and unknown-key packages and an unsigned repository are refused.
* `/usr/bin/xpm` takes plain words (`search`, `info`, `list`, `install`, `remove`, `update`, `upgrade`); the package manager itself is `/usr/lib/xpm/xpm`. The boot test installs and removes a signed test package on an installed disk; that disk alone gets a throwaway repository and key (`scripts/add-test-repo.sh`). A change needs an active SUS (or SUR) session: `xlin-privd` runs it as root in its own transient service and sends the output back. Install, remove and upgrade first show what is affected and ask.
* **Nothing can be installed yet:** there is no XlinOS package repository or signing key. CI proves a signed install inside the build tree, and on the installed system that the change reaches `xpm` as root; an install on an installed system has not been tested. `pinentry` is not included, so keys with a passphrase cannot be used on XlinOS.

## X6a specifics (desktop: screen, keyboard and mouse)

`build-x6a.sh` adds Wayland, wayland-protocols, libdrm, libdisplay-info, pixman, xkeyboard-config, libxkbcommon, libevdev, mtdev, libinput, libseat (through systemd-logind) and wlroots, all unchanged, with their licence files under `/usr/share/licenses`. The processor does the drawing (pixman); OpenGL (Mesa) and X11 programs are not included. `scripts/test-x6a.sh` runs wlroots' example compositor with a screen in memory. Nothing starts on a real screen yet: that is the next step.

## X6b specifics (desktop: text and windows)

`build-x6b.sh` adds libxml2, glib, libpng, freetype, fontconfig, fribidi, harfbuzz, cairo, pango, the DejaVu fonts and XDE, the Xlin Desktop Environment. Its window manager is labwc, installed as `xde` with its configuration folder and shown names changed (notice under `/usr/share/licenses/xde`); the wallpaper and status bar are XlinOS's own program, `desktop/xde-shell` (MIT OR Apache-2.0). Settings are in `image/desktop`, installed to `/etc/xdg/xde`. Start it on the console with `xde`; Windows key and space, or a right click, opens the menu. `boot-screen.py` starts it on a virtual screen and keeps a picture (`desktop.png`). There is no run bar, graphical program or graphical login yet, and the clock shows UTC until a time zone can be set.

## X6c specifics (login sessions)

The base's first systemd build has no PAM support, because Linux-PAM comes later. `build-x6c.sh` builds the same pinned systemd again with it and adds `pam_loginuid` and `pam_systemd` to `system-session`, so that a login gets a session, a runtime folder and, on the screen, access to the display and input devices. Which services are switched on is kept as it was.

## X6d specifics (logo at power on and off)

`build-x6d.sh` builds Plymouth (pinned upstream archive, no text or GTK support) and installs XlinOS's own theme from `image/splash`: the X of the logo on black with a turning ring in the logo's blue. It is shown only when the boot entry has the word `splash`. The installer adds it, with `quiet`, to the normal entry of a computer with a screen; the recovery, serial-console and installer entries are unchanged, and the USB installer shows no logo. The first-boot setup closes the picture before it asks its questions. `boot-screen.py` looks for the logo at power off and at the next power on and keeps both pictures (`splash-shutdown.png`, `splash-boot.png`). The logo itself belongs to Axion Co. (see `image/splash/NOTICE`).

## X7 specifics (graphics drivers)

The first layer under XDE. `build-x7a.sh` builds the X11 client libraries, CMake, the SPIR-V tools and LLVM with Clang; `build-x7b.sh` builds the LLVM to SPIR-V translator and Mesa with the drivers for Intel graphics, virtual machines (virgl) and drawing by the processor (llvmpipe). Sources and checksums are in `x7a-sources.list` and `x7b-sources.list`; the choices follow Beyond Linux From Scratch. Both take long, so CI keeps their files as cached layers (`scripts/x7-layer.sh`), and `build-x7.sh` unpacks the part the installed system needs and tests that Mesa draws with llvmpipe. Not included: AMD and NVIDIA drivers, Vulkan, video decoding, Xwayland. The present desktop still draws with the processor; the drivers are for the next desktop layers. Only the llvmpipe driver is run in CI; the Intel and virgl drivers are built but untested.

## Licensing

Scripts are tagged `GPL-3.0-or-later` like the other repository scripts. The commands are taken from the LFS book, whose instructions are published under the MIT licence. The packages that are built keep their own licences.
