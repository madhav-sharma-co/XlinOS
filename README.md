<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS

**XlinOS is the operating system built around the Xlin kernel.** It is an Axion Co. project, developed alongside the [Xlin kernel](https://github.com/madhav-sharma-co/Xlin).

The first engineering target is a reproducible **x86_64 UEFI virtual-machine image** that boots the Xlin kernel into a minimal, maintainable userspace. The initial milestone is a reliable serial-console system; a graphical desktop is a later milestone.

> **Development status: first live test image in progress.** `docs/LIVE-ISO.md` describes the terminal-only live ISO for the Dell Latitude 7390 test. It is CI-built from a pinned Xlin kernel, not validated on real hardware and not a release.
>
> **Earlier status: architecture and repository bootstrap.** This repository is newly initialized. No XlinOS image, installer, desktop, or end-to-end boot integration is available yet. The Xlin kernel currently documents a successful QEMU + OVMF boot to a serial shell using its own minimal test initramfs. That is a kernel test, not an XlinOS boot.

## Product direction

**Make it work completely first. Make it beautiful afterwards.** The near-term priority is a dependable, installable and maintainable operating system—not visual polish or future ecosystem services.

- [Product direction and priorities](docs/PRODUCT-DIRECTION.md): engineering priorities, the Personal/Professional/Business setup assistant, and future Xlin ID notes.
- [XPM product and integration plan](docs/XPM-PRODUCT-PLAN.md): one package-management interface over the Xlin, Nixpkgs, Flathub and selectively added backends.

These documents record product direction; they do not claim that planned features are implemented. The evidence-based engineering gates remain in [Roadmap](docs/ROADMAP.md).

## Relationship to Xlin

- **Xlin** owns the downstream kernel source pin, kernel configuration, patches, build and kernel-level boot validation.
- **XlinOS** owns the operating-system integration: root filesystem, initramfs integration, system services, system configuration, image assembly, installation and OS-level testing.
- XlinOS consumes versioned Xlin kernel artifacts. It must not silently duplicate or fork kernel build logic.

Kernel repository: [madhav-sharma-co/Xlin](https://github.com/madhav-sharma-co/Xlin)

## Initial platform

| Area | Initial decision |
|---|---|
| Architecture | x86_64 |
| Firmware | UEFI, tested with OVMF |
| First environment | QEMU virtual machine |
| Kernel | Xlin kernel; exact supported version is tracked in the integration manifest |
| First interface | Serial console |
| Userspace | Minimal Linux userspace, selected and documented before image implementation |
| Init | systemd is the proposed first target; integration is not yet implemented |
| Desktop | Out of scope for the first boot milestone |

These are initial development targets, not claims of completed support. See the [master architecture](docs/MASTER-ARCHITECTURE.md), [Architecture](docs/ARCHITECTURE.md) and [Roadmap](docs/ROADMAP.md). Related: [CLI specification](docs/CLI-SPECIFICATION.md), [security architecture](docs/SECURITY-ARCHITECTURE.md), [package management](docs/PACKAGE-MANAGEMENT.md), [development guide](docs/DEVELOPMENT.md), [build and testing](docs/BUILD-AND-TESTING.md).

## Project structure

```text
XlinOS/
├── crates/               # Rust: xlin-core library and the xlin CLI (read-only, not yet in the ISO)
├── docs/                 # Architecture, decisions and development guides
├── profiles/x86_64/      # Platform-specific OS profile
├── packaging/            # OS package and image integration
├── scripts/              # Reproducible build and developer tooling
├── tests/                # Image and VM integration tests
└── .github/workflows/    # Continuous integration
```

Try the CLI (needs Rust): `cargo run --release -p xlin-cli` shows the manual; see [CLI specification](docs/CLI-SPECIFICATION.md).

## Development principles

1. **Kernel boundary:** kernel development belongs in Xlin; OS integration belongs here.
2. **Reproducibility:** pin inputs, record versions and make image builds repeatable.
3. **Traceability:** every shipped kernel must identify its exact Xlin release and upstream base.
4. **Security:** minimize the base system, avoid running services unnecessarily and document trust boundaries.
5. **Honest status:** distinguish design, implemented, tested and hardware-validated features.
6. **Upstream respect:** preserve Linux kernel licensing, notices and attribution in the Xlin project and its distributed artifacts.

## Roadmap

1. Repository and architecture foundation.
2. Define the Xlin kernel artifact contract and supported userspace.
3. Build a minimal root filesystem and initramfs integration.
4. Assemble a bootable UEFI disk image.
5. Boot XlinOS in QEMU + OVMF and add repeatable smoke tests.
6. Add package management, system configuration and installation.
7. Evaluate graphics, desktop, networking and broader hardware support.

See [ROADMAP.md](docs/ROADMAP.md) for exit criteria.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md). Architecture changes should be recorded as short decision documents under `docs/decisions/`.

## Licensing

Licensing for each component and distributed image must be documented before redistribution. XlinOS must preserve the licences and notices of Xlin, Linux and every userspace component it ships. See [LICENSING.md](docs/LICENSING.md).
