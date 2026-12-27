<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS

**XlinOS is the operating system built around the Xlin kernel.** It is an Axion Co. project, developed alongside the [Xlin kernel](https://github.com/madhav-sharma-co/Xlin).

XlinOS is under active development. The repository currently contains a terminal-only live test ISO, a Rust system-management CLI and privilege helper, a source-built userspace bring-up pipeline, and installer components. These are development milestones, not a production release.

> **Current validation boundary:** the live ISO and source-built base are exercised in QEMU + OVMF by CI. The live ISO has a separate Dell Latitude 7390 test plan, but physical-hardware validation is not yet recorded. The source-built base and installer must not be described as generally hardware-supported or production-ready.

## Current status

| Area | Current state |
|---|---|
| Live test image | Terminal-only UEFI ISO using the pinned Xlin kernel and Arch userspace; built and self-tested in CI |
| Rust tools | `xlin-core`, `xlin` CLI and `xlin-privd` are in the workspace; CI runs formatting, Clippy, tests and a release build |
| Privilege model | SUS/SUR and PAM integration are implemented in the live-image path; keep the helper and account protections under security review |
| Package management | `xpm` is built into the live test image from a pinned source revision; a production repository, trusted project keyring and install workflow are not complete |
| Source-built base | LFS 13.1 systemd-method build scripts and CI stages exist; X3c produces a GPT/EFI disk image tested in QEMU; X4a/X4b are merged and X4c first-boot setup is in review |
| Installer | Disk, system-install and recovery components exist with CI coverage; physical-disk and real-hardware validation remain outstanding |
| Desktop | Not part of the current milestone |
| Release readiness | Development/test artifacts only; no production-ready XlinOS release |

For the authoritative stage-by-stage status and acceptance criteria, see the [roadmap](docs/ROADMAP.md), [master architecture](docs/MASTER-ARCHITECTURE.md), [live ISO notes](docs/LIVE-ISO.md), and [source-built base notes](base/README.md).

## Relationship to Xlin

- **Xlin** owns the downstream kernel source pin, kernel configuration, patches, build and kernel-level validation.
- **XlinOS** owns operating-system integration: userspace, initramfs integration, system services, system configuration, image assembly, installation and OS-level testing.
- XlinOS consumes versioned Xlin kernel artifacts. It must not silently duplicate or fork kernel build logic.

Kernel repository: [madhav-sharma-co/Xlin](https://github.com/madhav-sharma-co/Xlin)

## Initial platform

| Area | Initial target |
|---|---|
| Architecture | x86_64 |
| Firmware | UEFI, tested with OVMF |
| First environment | QEMU virtual machine |
| Kernel | Xlin, consumed as a pinned and checksum-verified release package |
| First interface | Serial/terminal console |
| Init | systemd |
| Desktop | Deferred until the core operating-system milestones are complete |

These are development targets. Passing a VM test does not establish physical-hardware compatibility.

## Repository structure

```text
XlinOS/
├── .github/workflows/  # CI for Rust, live ISO, installer and source-built base
├── base/               # LFS-method source-built userspace and image pipeline
├── crates/             # Rust: xlin-core, xlin CLI and xlin-privd
├── docs/               # Architecture, security, roadmap and development guides
├── kernel/             # Pinned Xlin kernel integration metadata
├── packaging/          # OS packaging integration
├── pins/               # External source pins, including XPM
├── profiles/           # x86_64 live-image profile
├── scripts/            # Image, source and verification tooling
└── tests/              # Repository, image, VM and installer tests
```

Try the CLI (requires the pinned Rust toolchain): `cargo run --release -p xlin-cli`. Running `xlin` without arguments displays its manual.

## Development principles

1. **Kernel boundary:** kernel development belongs in Xlin; OS integration belongs here.
2. **Reproducibility:** pin inputs, record versions and make image builds repeatable.
3. **Traceability:** every shipped kernel must identify its exact Xlin release and upstream base.
4. **Security:** minimize the base system, avoid unnecessary services and document trust boundaries.
5. **Honest status:** distinguish designed, implemented, CI-tested and hardware-validated features.
6. **Upstream respect:** preserve Linux kernel licensing, notices and attribution in Xlin and distributed artifacts.
7. **Safe installation:** destructive installer operations must validate their target and be tested against disposable virtual disks before hardware use.

## Roadmap

The current work is focused on completing and validating the source-built base, first-boot account setup, package trust/repository infrastructure, and installer safety. Desktop, Store, Secure Boot and additional architectures are later work.

See [ROADMAP.md](docs/ROADMAP.md) for milestone exit criteria and [BUILD-AND-TESTING.md](docs/BUILD-AND-TESTING.md) for what CI actually proves.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Architecture changes should be recorded as short decision documents under `docs/decisions/`.

## Licensing

Licensing is component-specific. Preserve the licences and notices of Xlin, Linux and every userspace component distributed in an image. See [LICENSING.md](docs/LICENSING.md).
