<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# XlinOS roadmap

A milestone is complete only when its exit criteria are met and evidence is recorded.

This roadmap has two layers. The **stages** below (added in Stage 0) order the new work: architecture, the Rust CLI foundation, privilege model, package management and the source-built base. The **milestones M0 to M5** further down are the original bring-up milestones; they are kept unchanged except for status notes, and the stages reference them. Architecture: [MASTER-ARCHITECTURE.md](MASTER-ARCHITECTURE.md). Source-built base and package manager plan: ADR-0001 (open PR #9, milestones X0 to X7).

## Stages

Each stage needs maintainer approval before it starts. Statuses are evidence-based.

| Stage | Goal | Status |
|---|---|---|
| 0 | Documented, reviewable development foundation (this change) | Merged (PR #10) |
| 1 | **First Xlin CLI milestone:** Rust workspace (`xlin-core`, `xlin`), the full no-argument manual, read-only commands, CI, Xlin v1.0.0 release pin. A CLI milestone only: it does not produce a bootable OS | Merged (PR #11). Open: the release-asset pin (see Stage 2) |
| 2 | CLI in the image: `xlin` and its manual shipped in the live ISO, self-test extended, prompt snippet | In review: Stage 2 pull request. `xlin` + manual in the ISO and the self-test extension are done; the prompt snippet and the release-asset pin are not (asset not reachable and no SHA-256 available to the session) |
| 3 | Security model design and first implementation: SUS/SUR over PAM, separate credentials, tests | In review: Stage 3 pull request (stacked on Stage 2). Decisions S1 to S4 and S8 taken; `xlin-privd`, PAM services, `xlin sus|sur` commands, VM tests and threat model written. Credential provisioning is done in the source-built base (first-boot setup) and SUR recovery with a printed key (S6); both VM tested only |
| 4 | XPM: pin, build, rename (ADR-0001 X0 to X2) | X0 to X2 done and merged in `Axion-Co/XLIN` (`xpm/`): pacman 7.1.0 pinned, built unmodified with its tests in CI, renamed to `xpm`. Package formats renamed (XBUILD, .xpkg.tar.*), library `libxlinpm`, signed-package test (throwaway keys) in CI, xpm built into the live ISO (pinned in `pins/xpm.env`). Open: a real XlinOS keyring and signing process, a package repository, an install test inside the booted image. Design: [XPM-DESIGN.md](XPM-DESIGN.md) |
| 5 | Source-built base: scripted LFS-method rootfs boots with the Xlin kernel (X3). Decisions: LFS 13.1 systemd, scripts in `base/`, split into X3a (pinned sources, cross toolchain, temporary tools) and X3b (final system, Xlin kernel, boot test) | X3a done and merged (PR #17; CI built the toolchain and passed the smoke test). X3b split in three: X3b-1 (chapter 7 + chapter 8 up to GCC) merged (PR #18), X3b-2 (rest of chapter 8: Ncurses to E2fsprogs, systemd, stripping, clean-up) merged (PR #19), X3b-3 (pinned Xlin kernel modules, ext4 root image, QEMU + OVMF boot, U8 check) merged (PR #20), X3c (GPT disk with an EFI system partition and GRUB, boot through UEFI) merged (PR #21); X4a (Linux-PAM and shadow with PAM) merged (PR #24); X4b (`xlin` and the SUS/SUR helper in the base, `sur` protected) merged (PR #25); X4c (first-boot gate and setup) in review. Package test suites skipped by decision. Whether the image boots is decided by the X3b-3 CI run (virtual machine only, no hardware); see [`base/`](../base/README.md) |
| 6 | Self-hosting packages, keyring, hardware userspace (X4 to X6) | Not started |
| 7 | Installer (if in scope, decision P-U1) and the XlinOS v1.0.0 release candidate, judged against the product acceptance criteria below | Started: `xlin-install-disk`, `xlin-install-system` and the recovery key work in CI (install onto an empty virtual disk, then boot). A bootable USB installer image is built and installs onto a blank NVMe disk in CI. The installer adds a firmware boot menu entry (tested with OVMF). Not done: hardware test |
| Later | XDE desktop, Store, applications, Secure Boot, other architectures | Not planned yet |

### Stage 0 acceptance criteria

1. The seven documents exist, are consistent with each other and with the code on `main`, and mark every unimplemented item as proposed. (Checked by `tests/docs-check.sh` for headers and links, and by review.)
2. No existing file, branch or pull request was deleted, merged or closed.
3. Existing `Repository checks` and `Live ISO` workflows pass on the pull request.
4. Open decisions are listed (MASTER-ARCHITECTURE section 13).

### Stage 1 acceptance criteria

See [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md) section 6. These criteria cover **only the Xlin CLI**: the no-argument manual, the preferred read-only commands reading real data on a stock runner, JSON output, colour rules, no privilege needed and no package commands. Meeting them does not make XlinOS v1.0.0 releasable; that is judged by the product criteria below.

### Stage 2 acceptance criteria

The ISO build includes the `xlin` binary and its manual built in CI; `xlinos-selftest` runs `xlin doctor --json` and requires exit 0 and valid JSON; the boot test still prints `XLINOS-SELFTEST: DONE failures=0`; the ISO builds from a published Xlin v1.0.0 release asset verified by SHA-256 instead of an expiring CI artifact.

### Stage 3 acceptance criteria

[SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) section 9. Evidence is in the Stage 3 pull request: local runs and the CI boot test lines `XLINOS-SELFTEST` for SUS and SUR.

### Stages 4 to 7 acceptance criteria

Exit evidence of ADR-0001 milestones X0 to X7 (green CI, boot in QEMU + OVMF, signed repository, laptop image, installer boot), restated in the pull request that starts each stage once the ADR is accepted.

## XlinOS v1.0.0 product acceptance criteria

XlinOS v1.0.0 is defined as a **genuinely bootable and usable command-line operating system**, not as the Xlin CLI. The CLI (Stage 1) is one required part of it. The criteria below are the release requirements for the whole product; none is met today. How each is tested is in [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md) section 7.

**Principle: use mature upstream Linux utilities.** Standard shell and file commands come from established projects, packaged and licensed as such (notices kept, source offered). The Xlin CLI does not implement `ls`, `cp`, `mv`, `rm`, `cat`, `ps`, `ip`, an editor or any other standard command. The package names below are proposals (decision P-U2); the requirement is the capability.

| # | Requirement | Capability and proposed upstream components | Evidence required |
|---|---|---|---|
| P1 | **UEFI boot** | Boots a disk image through UEFI (systemd-boot) with the Xlin v1.0.0 kernel release asset (verified by SHA-256 and, once it exists, signature), reaching a login prompt with no failed units | Scripted QEMU + OVMF boot in CI; boot on the Dell Latitude 7390 recorded by the maintainer with an `xlinos-hwreport`. If the laptop test is not done, the release notes say "not hardware-validated" |
| P2 | **Login** | Console and serial login (getty and `login`/PAM). No autologin, no empty or default password in a release image. A wrong password is refused | CI session test: correct login succeeds, wrong password fails |
| P3 | **Interactive Bash** | GNU Bash as the login shell: line editing, history, tab completion, job control, running `#!/bin/bash` scripts, the XlinOS prompt from `/etc/profile.d` | CI session test over the serial console |
| P4 | **Standard utilities** | GNU coreutils, util-linux, findutils, grep, sed, gawk, tar, gzip, xz, zstd, diffutils, procps-ng, kmod, shadow, plus `man-db` with manual pages so beginners can read `man ls` | A check that each listed command exists and runs `--version` or `--help` |
| P5 | **Files and directories** | Create, navigate, copy, move and delete files and directories; permissions and ownership (`chmod`, `chown`, `umask`); links; mounting | Scripted session performs each operation and checks the result |
| P6 | **Viewing and editing** | `cat`, `head`, `tail`, `less`; a terminal text editor (proposed GNU nano; vim optional) | Scripted session creates, edits, saves and re-reads a file |
| P7 | **Accounts and permissions** | Create and remove users and groups with home directories from `/etc/skel` (shadow-utils), set passwords through PAM, enforce permissions between users | Test: a second user cannot read the first user's `0700` home or write `/etc` |
| P8 | **Processes and services** | `ps`, `top`, `kill` (procps-ng); `systemctl` start, stop, enable and status; `journalctl`; clean shutdown and reboot | Test starts and stops a test unit, reads its log, reboots and powers off cleanly |
| P9 | **Networking and diagnostics** | systemd-networkd and systemd-resolved with DHCP, `ip`, `ping`, `ss`, `curl` with CA certificates, `iwd` for Wi-Fi, `dmesg`, `lspci`, `lsusb`, `df`, `free` | QEMU user-mode network test: address by DHCP, name resolution, HTTPS fetch. Wi-Fi is tested only by the maintainer on the laptop |
| P10 | **Xlin CLI and manual** | `xlin` with the complete manual (running `xlin` with no arguments) and the commands in [CLI-SPECIFICATION.md](CLI-SPECIFICATION.md), working in the booted system | The Stage 1 criteria, re-run inside the booted image |
| P11 | **XPM as a separate package manager** | `xpm` is a separate program from `xlin`; installs and removes a signed package from a repository, refuses an unsigned or altered one; `xlin` contains no package commands | Test in QEMU with a local signed test repository (depends on ADR-0001 X4 and X5) |
| P12 | **Security baseline** | No insecure defaults. The privilege levels offered in 1.0.0 follow [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md); which of SUS and SUR ship in 1.0.0 is decision U5. Whatever ships is implemented, tested and described in the manual | Security tests of that document, section 9, for the levels that ship |
| P13 | **Release hygiene** | Checksums, SBOM, package list, licence notices, source for GPL components, tested and untested environments stated | Review checklist in [DEVELOPMENT.md](DEVELOPMENT.md) section 7 |

Open questions for the product definition:

- **P-U1:** is the installer part of 1.0.0, or is 1.0.0 a bootable disk image plus the documented manual installation? (ADR-0001 places the installer at X7.)
- **P-U2:** confirm the upstream components, especially the editor and `man-db`.
- **P-U3:** is the 1.0.0 base the LFS-method build (ADR-0001, pending PR #9) or may the first 1.0.0 ship on the interim Arch base? The criteria above apply either way, but only the source-built base meets the long-term goal.

## M0 — Repository foundation
Status: in progress.

- [x] Establish repository and project boundary.
- [x] Document architecture and first platform target.
- [x] Define milestone exit criteria.
- [ ] Agree userspace, init system and package-source decision.
- [ ] Define kernel artifact hand-off with Xlin.

Exit: architecture decisions and ownership boundaries are clear; CI validates the repository skeleton.

## M1 — Kernel artifact integration
Status: not started.

- [ ] Select a versioned Xlin artifact or pin an experimental exact commit.
- [ ] Define artifact naming, metadata and checksum verification.
- [ ] Define kernel command line and initramfs compatibility requirements.
- [ ] Add integration manifest and validation tooling.

Exit: XlinOS verifies artifact architecture, version, source identity and checksum against its manifest.

## M2 — Minimal userspace
Status: not started.

- [ ] Record base-userspace and init-system decision.
- [ ] Define minimal package set and package trust policy.
- [ ] Assemble a root filesystem reproducibly.
- [ ] Configure users, groups, filesystem layout and essential services.
- [ ] Produce an SBOM/licence inventory.

Exit: a root filesystem is assembled from pinned inputs and passes structural checks.

## M3 — First XlinOS boot
Status: not started.

- [x] Initramfs: **not needed for the current kernel (decision 2026-12-23).** The Xlin v1.0.0 config builds in NVMe, SATA/AHCI, USB storage, virtio, ext4 and vfat, so `root=PARTUUID=...` boots without one (tested in QEMU with virtio only; NVMe/SATA/USB are built in by config, not yet tried on hardware). It would only help for eMMC/SD roots (`MMC_BLOCK` and `MMC_SDHCI` are modules) and for encrypted or LVM roots, which the kernel cannot do at all today (`BLK_DEV_DM`/`DM_CRYPT` are not set). Revisit when the kernel gains those (a change in the Xlin repository).
- [ ] Assemble a UEFI-bootable x86_64 disk image.
- [ ] Boot using QEMU + OVMF.
- [ ] Reach XlinOS userspace login or controlled serial shell.
- [ ] Verify PID 1, mounts and clean shutdown.

Exit: a fresh image reaches the documented userspace milestone in a VM, with logs retained by CI.

## M4 — Developer and system foundations
Status: not started.

- [ ] Add system identity and release metadata.
- [ ] Define package installation and update workflows.
- [ ] Add configuration and diagnostics tooling.
- [ ] Add recovery and image validation commands.
- [ ] Establish security update and vulnerability response processes.

Exit: a developer can install, inspect, update and recover a VM using documented procedures.

## M5 — Preview image
Status: not started.

- [ ] Publish reproducible VM images and checksums.
- [ ] Publish provenance, package manifest and licence notices.
- [ ] Document limitations and supported VM configuration.
- [ ] Add release smoke tests and rollback procedure.

Exit: another developer can verify, boot and smoke-test the image using published instructions.

## Later milestones

Graphics, desktop, installer, broader device support, ARM, Secure Boot and production update infrastructure are future milestones.
