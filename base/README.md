<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# XlinOS base (source-built userspace)

Roadmap Stage 5 builds the XlinOS base system from source with the method of **Linux From Scratch 13.1 (systemd)**. This folder holds the pinned inputs and the build scripts. The work is staged:

| Step | Content | Status |
|---|---|---|
| **X3a** | Pinned LFS sources, cross toolchain (LFS chapter 5) and temporary tools (chapter 6), built in CI | Implemented in this folder; CI result is reported in the pull request |
| X3b | LFS chapters 7 and 8 (chroot, final system), Xlin kernel, boot test in QEMU | Not started |

X3a does **not** produce a bootable system.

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
| `scripts/check-host.sh` | presence check of the host tools |

The CI workflow is `.github/workflows/base-x3a.yml`. It builds under `/opt/xlinos-lfs` as an unprivileged user (the only root call is the chroot of the smoke test) and uploads `xlinos-x3a-rootfs.tar.zst` as an artifact for 7 days.

## Trust: what is and is not pinned

* LFS publishes **MD5 only**. MD5 detects corruption and a mismatched mirror, not a determined attacker.
* `sources.sha256` is meant to hold SHA-256 values. A SHA-256 can only be recorded by looking at a downloaded file, so the first CI run lists the values it saw in `sources.sha256.generated` (artifact). Until a maintainer reviews that list and commits it to `sources.sha256`, the sources are **trusted on first use** (MD5 from LFS plus the hash observed once). After that, a changed file fails the build. `XLINOS_REQUIRE_PINNED=1` turns an unpinned file into a failure.
* The upstream release signatures (GPG) of the packages are not checked in X3a.

## Deviations from the book

Commands follow the book. Changes are marked `XLINOS:` in the scripts. Current ones:

* the host is the Ubuntu CI runner, prepared as LFS chapter 2 asks (`/bin/sh` is bash, `awk` is gawk);
* the target root is `/opt/xlinos-lfs` instead of `/mnt/lfs`;
* the book's single-line `sed` on `ltmain.sh` (binutils pass 2) fails the build if its line has moved;
* the glibc sanity checks of the book are turned into assertions;
* LFS ships Linux 7.1.8. Only its **userspace API headers** are installed in X3a, because Glibc needs them. XlinOS boots the Xlin 6.18 kernel in X3b; glibc is built with `--enable-kernel=5.10`. Whether glibc 2.44 runs correctly on kernel 6.18 is open item U8 in [MASTER-ARCHITECTURE.md](../docs/MASTER-ARCHITECTURE.md) and is tested in X3b, not here.

## Licensing

Scripts are tagged `GPL-3.0-or-later` like the other repository scripts. The commands are taken from the LFS book, whose instructions are published under the MIT licence. The packages that are built keep their own licences.
