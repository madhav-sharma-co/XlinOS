<!-- SPDX-FileCopyrightText: 2026 Axion Co. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->

# XlinOS roadmap

A milestone is complete only when its exit criteria are met and evidence is recorded.

This roadmap has two layers. The **stages** below (added in Stage 0) order the new work: architecture, the Rust CLI foundation, privilege model, package management and the source-built base. The **milestones M0 to M5** further down are the original bring-up milestones; they are kept unchanged except for status notes, and the stages reference them. Architecture: [MASTER-ARCHITECTURE.md](MASTER-ARCHITECTURE.md). Source-built base and package manager plan: ADR-0001 (open PR #9, milestones X0 to X7).

## Stages

Each stage needs maintainer approval before it starts. Statuses are evidence-based.

| Stage | Goal | Status |
|---|---|---|
| 0 | Documented, reviewable development foundation (this change) | In review: documentation pull request, no code |
| 1 | `xlin` CLI 0.1 foundation: Rust workspace (`xlin-core`, `xlin`), read-only commands, CI, Xlin v1.0.0 release pin | Not started, needs approval |
| 2 | CLI in the image: `xlin` shipped in the live ISO, self-test extended, no-argument overview, prompt snippet | Not started |
| 3 | Security model design and first implementation: SUS/SUR over PAM, separate credentials, tests | Not started; blocked by decisions S1 to S4 |
| 4 | XPM: pin, build, rename (ADR-0001 X0 to X2) | Not started; blocked by decision U2 |
| 5 | Source-built base: scripted LFS-method rootfs boots with the Xlin kernel (X3) | Not started |
| 6 | Self-hosting packages, keyring, hardware userspace (X4 to X6) | Not started |
| 7 | Installer and first XlinOS 1.0.0 release candidate (X7) | Not started |
| Later | XDE desktop, Store, applications, Secure Boot, other architectures | Not planned yet |

### Stage 0 acceptance criteria

1. The seven documents exist, are consistent with each other and with the code on `main`, and mark every unimplemented item as proposed. (Checked by `tests/docs-check.sh` for headers and links, and by review.)
2. No existing file, branch or pull request was deleted, merged or closed.
3. Existing `Repository checks` and `Live ISO` workflows pass on the pull request.
4. Open decisions are listed (MASTER-ARCHITECTURE section 13).

### Stage 1 acceptance criteria

See [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md) section 6 (nine numbered criteria, including `xlin` reading real data on a stock runner, JSON output, colour rules, no privilege needed, no package verbs).

### Stage 2 acceptance criteria

The ISO build includes the `xlin` binary built in CI; `xlinos-selftest` runs `xlin diagnose --json` and requires exit 0 and valid JSON; the boot test still prints `XLINOS-SELFTEST: DONE failures=0`; the ISO builds from a published Xlin v1.0.0 release asset verified by SHA-256 instead of an expiring CI artifact.

### Stage 3 acceptance criteria

[SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) section 9.

### Stages 4 to 7 acceptance criteria

Exit evidence of ADR-0001 milestones X0 to X7 (green CI, boot in QEMU + OVMF, signed repository, laptop image, installer boot), restated in the pull request that starts each stage once the ADR is accepted.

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

- [ ] Build initramfs integration that mounts and enters the root filesystem.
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
