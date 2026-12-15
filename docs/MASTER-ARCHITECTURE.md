<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS master architecture specification

Status: **Stage 0 proposal for maintainer review.** Nothing in the "Planned" column below exists yet. Marks used throughout: **Implemented** (in `main`, with CI evidence), **Proposed** (written down, not built), **Unresolved** (a maintainer decision is needed).

This document is the master. [ARCHITECTURE.md](ARCHITECTURE.md) is the earlier, shorter boot-path note and stays valid; where the two differ, this one wins and the difference is listed in section 12.

## 1. Identity

| Item | Value |
|---|---|
| Organization | Axion Co. |
| Ecosystem | XLIN (hub: <https://github.com/Axion-co/XLIN>) |
| Kernel | Xlin, <https://github.com/madhav-sharma-co/Xlin>, v1.0.0 (Linux 6.18.64 base, release `6.18.64-xlin`) |
| Operating system | XlinOS, <https://github.com/madhav-sharma-co/XlinOS> (this repository) |
| Target version | XlinOS v1.0.0 on Xlin v1.0.0 |

XlinOS and the Xlin kernel are independent products with separate repositories and separate release cycles. XlinOS never copies kernel source. The XLIN hub repository describes the ecosystem and links to both; it is not a build dependency.

## 2. What exists today

Evidence: repository inspected at `main` = `2ecf514` on 2026-12-06. See [section 11](#11-repository-state-at-stage-0-start) for the full inventory.

| Area | State | Evidence |
|---|---|---|
| Arch-based live test ISO (terminal only, UEFI, systemd-boot, squashfs + overlay in RAM) | **Implemented** | `scripts/build-live-iso.sh`, `docs/LIVE-ISO.md`; CI run on `main` green (Live ISO, run 47535768137) |
| Pinned Xlin kernel consumption with checksum and commit verification | **Implemented** | `kernel/xlin-pin.env`, `scripts/verify-kernel-package.sh` |
| QEMU + OVMF boot self-test of the live ISO | **Implemented** | `tests/boot-live-iso.sh`, `xlinos-selftest` |
| Hardware report tool for the Dell Latitude 7390 | **Implemented** (untested on the real laptop) | `xlinos-hwreport` |
| Repository structure self-test | **Implemented** | `tests/repository-selftest.sh`, workflow `repository.yml` |
| Xlin CLI, `xlin-core` library | **Proposed** (this document) | none |
| XPM | **Proposed**; ADR-0001 (open PR #9) proposes a renamed pacman fork | PR #9, not merged |
| XDE desktop | **Proposed**; earlier Arch/Hyprland/compositor work exists only in unmerged PRs and old branches | PRs #1 to #6 |
| LFS-based source-built base | **Proposed**; ADR-0001 | PR #9 |
| Installer | **Proposed**; earlier installer work exists only in unmerged PRs #1 to #3 | PRs #1 to #3 |
| Real-hardware validation | **Not done** | `docs/LIVE-ISO.md` |

## 3. System overview

```text
                       Axion Co. / XLIN ecosystem hub (Axion-co/XLIN)
                                        |
             +--------------------------+--------------------------+
             |                                                     |
   Xlin kernel repo (v1.0.0)                              XlinOS repo (this)
   source pin, config, build,                             OS integration
   package, kernel validation                                      |
             |  versioned, checksummed artifact                    |
             +----------------------------------------------------->
                                                                   |
        +---------------+----------+-----------+---------+---------+------------+
        |               |          |           |         |                      |
    Xlin Core        Xlin CLI     XPM         XDE    Tools, libraries,      Installer, boot,
    (OS base)        `xlin`      `xpm`     (desktop) apps, Store           services, config,
        ^               |          |                                       security
        |               v          v
        +----- xlin-core library (Rust) -----+
```

Boot path (target):

```text
UEFI firmware -> systemd-boot -> Xlin kernel (EFI stub) + initramfs -> systemd (PID 1)
              -> XlinOS base userspace -> login (getty / later XDE session)
```

Today this path is implemented only inside the Arch-based test ISO. The long-term source-built base is described in [section 9](#9-os-foundation-and-transition).

## 4. Components, responsibilities and interfaces

### 4.1 Xlin Core (operating system foundation)

The root filesystem layout, base userspace, init (systemd), boot integration, default configuration, release metadata (`/usr/lib/os-release`) and the kernel integration contract. It is a set of files and packages, not a program.

Interfaces: consumes the Xlin kernel artifact ([section 5](#5-kernel-integration-contract)); exposes `/usr/lib/os-release`, systemd units and configuration under `/etc/xlin/` (proposed path; **Unresolved** until the configuration layout is decided).

### 4.2 Xlin CLI (`xlin`)

Rust executable for system management only. Detailed rules: [CLI-SPECIFICATION.md](CLI-SPECIFICATION.md). It reads system state through `xlin-core` and operating-system interfaces; it never installs or removes packages and does not re-implement standard shell or file commands (those come from mature upstream utilities, section 4.8).

Preferred commands: `xlin help`, `xlin --version`, `xlin system info`, `xlin hardware info`, `xlin user info`, `xlin service list`, `xlin process list`, `xlin security status`, `xlin doctor`.

**Running `xlin` with no arguments displays the complete, beginner-friendly XlinOS command manual** (command explanations, examples, privilege levels, troubleshooting, directions to XPM). This is part of the first CLI milestone, not deferred to 1.0.0.

### 4.3 `xlin-core` library

A Rust library crate with the reusable, tested system-management logic: reading system information, hardware information, services, users, security status and diagnostics through established interfaces (`/proc`, `/sys`, `os-release`, systemd D-Bus or `systemctl`, `/etc/passwd` via libc). The CLI is a thin presentation layer over it. Other components (XDE settings, installer, XPM hooks) may link it later.

Rules: no global state, no privileged operations hidden inside read functions, every function returns a typed result that serialises to JSON, errors are typed (no panics for expected failures).

### 4.4 XPM (`xpm`)

The only package-management interface. Responsibilities and the open choice between a pacman fork and alternatives are in [PACKAGE-MANAGEMENT.md](PACKAGE-MANAGEMENT.md). `xlin` never duplicates it. `xlin` may *report* package-related system facts (for example "N packages installed") only by calling XPM's read-only interface once it exists.

### 4.5 XDE (Xlin Desktop Environment)

Hybrid desktop environment. **Out of scope until after XlinOS v1.0.0 core milestones.** Earlier compositor and installer work (PRs #3, #4, #5) targets a different, Arch-based tree that no longer exists on `main`; it is preserved on its branches and is not part of this architecture until a maintainer decision says how to re-use it (section 10).

### 4.6 Tools, libraries, applications and Store

Placeholders. No design is committed. A Store, if built, sits on top of XPM and must not bypass it.

### 4.7 Installer, boot integration, services, configuration, security

| Component | Proposed ownership | State |
|---|---|---|
| Installer | XlinOS repo, UEFI + ext4 + systemd-boot first; must reuse the safety rules from PRs #1 to #3 (target validation, protect install medium) | Proposed |
| Boot integration | `profiles/`, `scripts/`; systemd-boot, kernel entry, initramfs | Live ISO part Implemented |
| Services | systemd units shipped by packages | Proposed |
| Configuration | `/etc/xlin/` plus systemd drop-ins | Unresolved |
| Security | [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) | Proposed |

### 4.8 XlinOS v1.0.0 as a command-line operating system

XlinOS v1.0.0 is defined as a **genuinely bootable and usable command-line operating system**: UEFI boot and login, an interactive Bash shell, standard filesystem and text utilities, file and directory management, viewing and editing text, user accounts with home directories and permissions, basic process and service management, basic networking and diagnostics, the Xlin CLI with its complete manual, and XPM as a separate package manager.

The first Xlin CLI development milestone (Stage 1) and the XlinOS v1.0.0 product acceptance criteria are **separate**: Stage 1 delivers only the CLI; the product criteria (P1 to P13 in [ROADMAP.md](ROADMAP.md)) cover the whole OS and are tested as described in [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md) section 7.

Standard commands come from mature upstream projects (GNU Bash, coreutils, util-linux, findutils, procps-ng, shadow, systemd, iproute2 and the like, proposed). They are packaged and licensed as upstream components, and `xlin` neither re-implements nor wraps them.

## 5. Kernel integration contract

Source of truth for kernel facts is the Xlin repository (`docs/XLINOS-DEVELOPMENT.md`, `docs/PACKAGING-PLAN.md`, `docs/RELEASE-NOTES.md`). Summary as of Xlin v1.0.0:

| Fact | Value |
|---|---|
| Release identity | `6.18.64-xlin`, upstream commit `fd7cfd39c88596fec816639ad83cbf3e9d316372` |
| Package | `xlin-<release>.tar.zst` with kernel (EFI stub), signed modules, config, System.map, minimal initramfs, `xlin-run`, `SOURCE-PIN.txt`, SBOM, `SHA256SUMS` |
| Module signatures | signed at build; enforcement is the launcher's choice (`module.sig_enforce=1` in `xlin-run`) |
| Security features | AppArmor built in and enabled, Yama, Landlock, lockdown LSM (mode `none`), KASLR, signed modules |
| Release package signing | **none yet**: CI packages are unsigned, the maintainer signs `SHA256SUMS` offline |
| Hardware | validated in QEMU + OVMF; Dell Latitude 7390 drivers built, not yet tested on the laptop |

What XlinOS currently pins: Xlin commit `aa141a5` (a CI artifact that expires after 30 days), which is an ancestor of the `v1.0.0` tag (the tag adds one documentation commit, #28). **Required next integration step (Stage 1):** replace the expiring CI-artifact pin by the published `v1.0.0` GitHub release asset, verified by SHA-256 and, once it exists, by the maintainer's signature. Decision recorded here; implementation is not part of Stage 0. **Stage 1 status: not done.** The release asset could not be downloaded or verified from the Stage 1 session (access to the kernel repository's release assets was denied), so `kernel/xlin-pin.env` is unchanged. The maintainer can switch the pin by downloading the `v1.0.0` asset, recording its SHA-256 in `kernel/xlin-pin.env` and updating the Live ISO workflow and `scripts/verify-kernel-package.sh` (which checks the source commit against the pin; the tag commit differs from `aa141a5`).

XlinOS must not track a moving kernel branch and must not rebuild the kernel.

## 6. Repository layout

Principle: add directories, do not move existing files. Everything below marked *new* is created only when its stage begins, not in Stage 0.

```text
XlinOS/
├── docs/                     existing: ARCHITECTURE, ROADMAP, LICENSING, LIVE-ISO; Stage 0 adds the rest
│   └── decisions/            ADRs (ADR-0001 is open as PR #9)
├── kernel/                   existing: xlin-pin.env (kernel integration contract lives here)
├── profiles/x86_64/          existing: Arch-based live-ISO profile (kept as the test environment)
├── packaging/                existing placeholder; XPM build recipes later
├── scripts/                  existing: build-live-iso.sh, verify-kernel-package.sh
├── tests/                    existing: repository-selftest.sh, boot-live-iso.sh
├── .github/workflows/        existing: repository.yml, live-iso.yml
├── Cargo.toml                new (Stage 1): workspace root for the Rust crates
├── crates/                   new (Stage 1)
│   ├── xlin-core/            library
│   └── xlin-cli/             binary named `xlin`
├── config/                   new (when configuration layout is decided)
└── base/                     new (X3 of ADR-0001): scripted LFS-method build, only after approval
```

Small components stay in this repository. The XPM source is the single exception under discussion (ADR-0001 asks for a separate `xpm` repository because it is a fork of third-party GPL code with its own history); that is a maintainer decision, marked **Unresolved**.

## 7. Technical decisions and rationale

| # | Decision | Rationale |
|---|---|---|
| D1 | The CLI is written in Rust, in this repository, as two crates (`xlin-core`, `xlin-cli`) | Memory safety for a privileged tool, one static binary, strong typing for JSON output; one repository avoids version skew with the OS |
| D2 | `xlin` manages the system; `xpm` manages packages; they never overlap | Clear ownership, single trust path for software installation |
| D3 | Read paths first: the first CLI release only reads state, but ships the complete manual | Cannot damage a system; avoids shipping unfinished privilege handling; a beginner gets full guidance from the first release |
| D10 | Standard commands come from mature upstream utilities; `xlin` implements none of them | Do not reinvent established functionality; smaller, safer CLI |
| D11 | Original Rust components: `MIT OR Apache-2.0` (approved by the maintainer; applied in Stage 1) | Rust-ecosystem norm, reusable, explicit patent grant; XPM stays GPL and separate |
| D4 | Privilege uses PAM, polkit or `sudo`/`su` rules, never custom credential storage | Established, audited mechanisms; see SECURITY-ARCHITECTURE.md |
| D5 | Human output by default, `--json` for machines, stable JSON schema per command | Scriptability; testable output |
| D6 | The Arch-based ISO stays as the test vehicle until a source-built base boots | Preserves working hardware-test path (task requirement) |
| D7 | Kernel is consumed as a verified release artifact, never rebuilt here | Keeps the two products independent |
| D8 | systemd is the init system (matches LFS systemd edition, matches the live ISO) | One init for test and target environments |
| D9 | Documentation CC-BY-4.0; original software licensed file by file | Matches the existing repository policy ([LICENSING.md](LICENSING.md)) |

## 8. Dependencies and integration points

| Dependency | Used by | Policy |
|---|---|---|
| Xlin kernel release | Core, ISO | pinned, verified |
| systemd | Core, `xlin` (services) | read via D-Bus or `systemctl`; version follows the base |
| PAM / polkit / sudo | privilege model | system configuration, not reimplemented |
| Rust toolchain (stable) | CLI | pinned in `rust-toolchain.toml` in Stage 1 |
| Rust crates | CLI | minimum set (argument parsing, JSON serialisation, error handling); each added crate needs a reason in the PR and `cargo deny`/licence review; **no network or async runtime in 0.1** |
| `linux-firmware` | hardware | pinned and licence-recorded; cannot be built from source |
| Arch packages | test ISO only | unchanged |

## 9. OS foundation and transition

Long-term target: a source-built, Linux-From-Scratch-method, systemd-edition base. Temporary: the existing Arch-based test ISO.

**LFS version.** ADR-0001 (PR #9) names LFS 13.0. The current official stable release is **LFS 13.1 (published 2026-09-01; systemd edition, files `LFS-SYSD-BOOK-13.1`; glibc 2.44, GCC 16.2.0, binutils 2.47, Linux 7.1.8)**, per linuxfromscratch.org. The development book is a later snapshot (`r13.1-45-systemd`, 2026-11-30, Linux 7.3.6, systemd 262.2) and is not a release. Recommendation: adopt **13.1** and update ADR-0001 before X3. Important: LFS builds its own kernel; XlinOS skips the book's kernel chapter and installs the Xlin kernel instead, so the book's kernel version is irrelevant to the Xlin pin (6.18.64). Mixing a newer-than-kernel glibc is supported by the usual kernel-headers rules but **must be verified** (Unresolved: minimum kernel required by the chosen glibc against 6.18.64).

Transition strategy:

```text
T0  Today        Arch userspace + Xlin kernel (live ISO)          hardware test vehicle
T1  Stage 1-2    Rust CLI developed and tested in CI on the Arch ISO (and on plain Linux in CI)
T2  X0-X2        XPM source pinned, built, renamed (separate track, needs maintainer decisions)
T3  X3           scripted LFS 13.1-method rootfs tarball boots in QEMU with the Xlin kernel
T4  X4-X6        base packaged with XPM; hardware userspace built; laptop image from new base
T5  X7           installer; Arch ISO retired only after T4 passes the same self-test and laptop test
```

Rules: never delete the Arch path before the source-built path passes the same tests (`xlinos-selftest`, QEMU boot, laptop report); firmware stays binary; every LFS step is a script with pinned URL and SHA-256; no full source build starts without approval (Stage 0 does not start it).

## 10. Existing proposals and open pull requests (not modified)

| PR | Title | Branch state | Disposition in this architecture |
|---|---|---|---|
| #9 | ADR-0001 LFS base and xpm | clean, open | Adopted as direction with changes: LFS 13.1 instead of 13.0; XPM details deferred to PACKAGE-MANAGEMENT.md |
| #6 | Restore 0.1 ISO baseline (`8c461f9`) | conflicts with `main` (dirty) | Superseded in intent by the live ISO now on `main`; maintainer to close or rebase |
| #5 | Own compositor, `xlin.conf`, lock screen fix | conflicts | XDE input material; deferred |
| #4 | Logout and lock screen fixes | conflicts | XDE input material; deferred |
| #3 | Full-screen installer | conflicts | Installer input material (disk safety logic worth re-using); deferred |
| #2 | Harden installer target selection | conflicts, draft | Installer input; deferred |
| #1 | Installer success reporting | conflicts | Installer input; deferred |

None was merged, closed or edited. PRs #1 to #5 target a tree layout (`profile/`, `build.sh`) that no longer exists on `main`.

## 11. Repository state at Stage 0 start

- `main` at `2ecf514`: documentation (README, CONTRIBUTING, four files under `docs/`, three sub-READMEs), the live-ISO scripts and tests, one x86_64 profile, two workflows; no `LICENSE` file; no Rust code; no tags or releases.
- Branches: `main` plus 20 others (installer, compositor, desktop and `ci-shots-*` screenshot branches, `restore/iso-baseline-8c461f9`, `docs/adr-lfs-base-xpm`, two live-ISO feature branches already merged).
- CI on `main`: *Repository checks* (static) and *Live ISO* (builds in an Arch container, boots in QEMU + OVMF), both green at the last run (2026-12-05).

## 12. Differences from ARCHITECTURE.md

1. ARCHITECTURE.md calls the userspace decision "not yet frozen". Here: Arch test ISO now, LFS-method base later, decided in direction (ADR-0001, PR #9 pending).
2. ARCHITECTURE.md lists "package and update management" generically; here it is XPM, exclusively.
3. ARCHITECTURE.md has no CLI or privilege model; they are added here.

## 13. Unresolved decisions

| # | Question | Needed by |
|---|---|---|
| U1 | ~~Approve `MIT OR Apache-2.0` for original Rust components~~ **Resolved:** approved by the maintainer and applied in Stage 1. No project-wide licence is added; no root `LICENSE` file exists | resolved |
| U9 | Product questions P-U1 (installer in 1.0.0?), P-U2 (upstream component list, editor, `man-db`), P-U3 (is the 1.0.0 base the LFS-method build?), see [ROADMAP.md](ROADMAP.md) | before Stage 5 |
| U2 | XPM base: fork of pacman (ADR-0001) versus another approach; separate repository or not | before X0 |
| U3 | ~~Confirm LFS 13.1 instead of 13.0~~ **Resolved:** LFS 13.1 (systemd) chosen by the maintainer; sources pinned in `base/` | resolved |
| U4 | Configuration layout (`/etc/xlin/`) | Stage 2 |
| U5 | SUS and SUR mechanism (PAM stack, sudo or polkit, account names) | before any privileged `xlin` command |
| U6 | Release signing key (offline, maintainer) | before a signed XlinOS or kernel release |
| U7 | Fate of PRs #1 to #6 | maintainer |
| U8 | Glibc 2.44 / kernel 6.18.64 compatibility for the LFS 13.1 base (X3a builds glibc with `--enable-kernel=5.10` against the Linux 7.1.8 API headers that LFS ships; running it on the Xlin kernel is tested in X3b-3 by a 13-interface C test and a full systemd boot in QEMU; see base/README.md for what that does and does not show) | X3b |
