<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# ADR-0001: XlinOS is built from source (Linux From Scratch method) with `xpm`, a renamed pacman

Status: **proposed by the maintainer 2026-12-06; this document records the decision and the open points.** It replaces the earlier interim assumption "Arch userspace via pacstrap" for XlinOS 1.0. The Arch-based live image (`docs/LIVE-ISO.md`) stays as the hardware-test vehicle until the new base boots.

## Decision

1. **Base system: built from source, following Linux From Scratch 13.0 (systemd edition).** XlinOS does not take Arch binaries. A scripted, pinned, reproducible build (cross-toolchain, temporary tools, final system) produces the root file system in CI. The LFS book is the recipe, not a manual process: every step is a script, every source tarball is pinned by URL and SHA-256.
2. **Package manager: `xpm` (Xlin Package Manager), a fork of pacman.** We do not write a package manager from scratch and we do not ship another project's under its own name. We take pacman (libalpm, `pacman`, `makepkg`, `pacman-key` and friends) at a pinned release, rename it, remove its branding, and improve it where XlinOS needs it.
3. **Kernel:** the Xlin kernel (v1.0.0 release package), unchanged.

## Licence and attribution (non-negotiable)

pacman is **GPL-2.0-or-later**. Forking, renaming and modifying it is allowed. That obliges us to:

- keep every upstream copyright and licence notice and the licence text in the xpm source;
- mark modified files as changed, and state in a `NOTICE`/`README` that xpm is derived from pacman and who wrote it;
- release xpm's complete source under GPL-2.0-or-later and offer it with every binary.

"Remove their branding" therefore means: names, logos, ASCII art, URLs, default repository names and paths, error messages and man pages, in the source as well as in what users see. It does **not** mean removing authorship or licence notices, which would be a licence violation and contradicts the Xlin rule that upstream projects are always named as the source.

## Rename map (proposal)

| Upstream | xpm |
|---|---|
| `pacman` | `xpm` |
| `makepkg` | `xpm-build` |
| `libalpm` | `libxpm` |
| `pacman-key` | `xpm-key` |
| `pacman.conf`, `makepkg.conf` | `xpm.conf`, `xpm-build.conf` |
| `/var/lib/pacman`, `/var/cache/pacman`, `/etc/pacman.d` | `/var/lib/xpm`, `/var/cache/xpm`, `/etc/xpm.d` |
| `PKGBUILD` | `XBUILD` (open point: keep a compatibility reader?) |
| `.pkg.tar.zst` | `.xpkg.tar.zst` (open point) |
| `.PKGINFO`, `.BUILDINFO`, `.MTREE` | `.XPKGINFO`, `.XBUILDINFO`, `.XMTREE` |

## Improvements to consider (to be chosen, each as its own reviewed change)

- Repository and package signing with an XlinOS keyring (the release key is created offline by the maintainer).
- Reproducible packages by default (fixed timestamps and ordering, recorded build info).
- Transactions with rollback (snapshots) and clearer failure recovery.
- `xpm doctor` (file/owner/permission verification, missing dependencies, orphan report).
- Security-advisory awareness hooked to the Xlin security-update process.
- A smaller, clearer build-recipe format and helpful diagnostics.

## Milestones

| | Milestone | Exit evidence |
|---|---|---|
| X0 | This ADR; pin pacman 7.1.0 (exact tag and commit); maintainer creates the `xpm` repository | ADR merged; pin recorded |
| X1 | Build unmodified pacman 7.1.0 from the pinned source in CI and pass its test suite | green CI |
| X2 | Rename and rebrand to xpm; keep the test suite green; attribution `NOTICE` | green CI; grep proves no upstream branding left outside notices |
| X3 | Scripted LFS 13.0 toolchain and base system in CI, producing a root file system tarball | tarball boots under QEMU + OVMF with the Xlin kernel |
| X4 | Package the base with `xpm-build`; bootstrap `xpm` inside the new system | system installs and updates its own packages |
| X5 | XlinOS package repository and keyring | signed repository served and verified |
| X6 | Hardware userspace built from source: firmware, iwd, bluez, alsa, systemd-boot, AppArmor tools | Latitude 7390 live image from the new base |
| X7 | Installer (UEFI, ext4, systemd-boot, users) | install and boot in QEMU, then on the laptop |

## Risks, stated plainly

- Building the whole system from source is a large, long project; each stage needs hours of CI. It is feasible by stages, but XlinOS 1.0 will be small (terminal system and installer), with a desktop as a later milestone.
- Firmware blobs (Wi-Fi, Bluetooth, GPU) cannot be built from source; they come from the upstream `linux-firmware` repository, pinned and verified, with their licences recorded.
- A renamed pacman keeps pacman's package semantics. Any incompatible change (file names, formats) means Arch packages can no longer be used directly, which is intended.

## Open points for the maintainer

1. Create the repository `madhav-sharma-co/xpm` (repositories are created by the maintainer; Claude is then given push access).
2. Confirm the rename map, especially `XBUILD` and `.xpkg.tar.zst`.
3. Confirm the interim plan: keep the Arch-based live ISO for the hardware test until X3 produces a bootable base.
