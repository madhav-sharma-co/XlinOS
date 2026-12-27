<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Build and testing

Status key: **Exists** means the implementation is present; **CI-tested** means the named workflow exercises it; **Not hardware-validated** means no physical-device result is recorded. A CI job may cover only part of a feature.

## 1. What builds today

| Target | How | Where it runs | Status |
|---|---|---|---|
| Repository self-test | `bash tests/repository-selftest.sh` | any shell with `bash` and `grep` | Exists |
| Kernel package download | `scripts/fetch-kernel-package.sh DOWNLOAD_DIR` (HTTPS, release asset named in `kernel/xlin-pin.env`) | CI | Exists |
| Kernel package verification | `scripts/verify-kernel-package.sh DOWNLOAD_DIR OUT_DIR` against `kernel/xlin-pin.env` | CI (needs `zstd`) | Exists |
| Live ISO (Arch userspace + Xlin kernel) | `scripts/build-live-iso.sh KERNEL_PKG_DIR OUT_DIR` as root inside an `archlinux` container with `arch-install-scripts squashfs-tools libisoburn mtools dosfstools zstd bc` | CI job `live-iso` (privileged Docker) | Exists |
| UEFI boot self-test | `tests/boot-live-iso.sh ISO LOG` (QEMU + OVMF, passes only on `XLINOS-SELFTEST: DONE failures=0`) | CI | Exists |
| Rust workspace (`xlin-core`, `xlin-cli`, `xlin-privd`) | `cargo build --release --locked` | CI (`Rust CLI` workflow) | Exists; CI-tested |
| Source-built base | scripted LFS 13.1-method build, X3a through X3c and X4 stages | CI (`base-x3a.yml`, `base-x3b3.yml`) | Exists; VM-tested stages vary; see `base/README.md` |

## 2. Test layers

| Layer | What it proves | Tooling | Status |
|---|---|---|---|
| Static repository checks | required files exist; contract strings present | `tests/repository-selftest.sh` | Exists |
| Documentation checks | relative links resolve; SPDX header present; Markdown checks | `tests/docs-check.sh` | Exists |
| Unit tests | `xlin-core` and CLI tests | `cargo test --workspace --locked` | Exists; CI-tested |
| Output and CLI integration tests | human and JSON output, colour, schema validation and exit codes | `cargo test` and Rust workflow | Exists; CI-tested |
| Integration (generic Linux) | the real `xlin` binary on a stock CI runner | GitHub Actions `ubuntu-24.04` | Exists; CI-tested |
| Integration (XlinOS image) | `xlin` and SUS/SUR inside the booted ISO | `xlinos-selftest` | Exists (CI boot test, QEMU only) |
| Boot tests | kernel + initramfs + systemd + userspace in a VM | QEMU + OVMF | Exists for the live ISO |
| Hardware tests | drivers on the Dell Latitude 7390 | maintainer, `xlinos-hwreport` | Not done |

What the existing CI does **not** prove (from `docs/LIVE-ISO.md`): Wi-Fi, Bluetooth, sound, touchpad, backlight, suspend, battery, graphics, Secure Boot, any other hardware.

## 3. Running the checks locally

```sh
bash tests/repository-selftest.sh      # structure
bash tests/docs-check.sh               # documentation links and headers
```

The ISO build needs root and an Arch container and is run by CI; do not run it on a host you care about (it uses `pacstrap`, loop devices and chroots).

## 4. CI rules

- Workflows keep `permissions: contents: read` unless a step needs more, and the reason is written next to it.
- Third-party actions are currently referenced by major-version tags (for example, `actions/checkout@v4`). Pin each third-party action to a reviewed full commit SHA before producing a release; until then, the action tag is a mutable supply-chain input.
- Artifacts keep short retention; images are never published automatically.
- A failing gate is never loosened to get a green run; the cause is explained in the pull request.
- The `Rust CLI` workflow (`.github/workflows/rust.yml`) runs `fmt`, `clippy -D warnings`, `cargo test` as an unprivileged user, a release build and the real binary on the runner, on pushes and pull requests. The "licence check" is currently a check that the dependency tree has **no external crates** (`cargo metadata`); a full licence-inventory check becomes necessary only when a third-party crate is added.
- The `Live ISO` workflow builds `xlin` and `xpm` into the terminal-only test image and boots a self-test copy in QEMU + OVMF. The Xlin kernel is pinned to a published release package and verified by SHA-256. This is VM evidence only; it does not establish physical-hardware compatibility. The image's XPM configuration does not yet provide a production XlinOS repository or trusted project keyring.

## 5. Reproducibility

Pin every input (kernel release and checksum, package sources, tool versions), record them in the build info (`BUILD-INFO.txt` already records the kernel, source pin, package count and image hash), and avoid host modification. The Arch-based ISO is **not** reproducible bit for bit (rolling Arch repositories); that is a known property of the test environment and a reason for the source-built base. Reproducibility of the future base is an acceptance criterion of ADR-0001 X3.

## 6. Acceptance criteria: first Xlin CLI development milestone (Stage 1)

This milestone covers **only the Xlin CLI**. It does not produce a bootable operating system; the whole product is judged by section 7. All criteria must hold, with evidence recorded in the pull request.

1. `crates/xlin-core` and `crates/xlin-cli` exist; `cargo build --release` produces an executable named `xlin`.
2. Running `xlin` with no arguments exits 0 and displays the complete manual with every section required by [CLI-SPECIFICATION.md](CLI-SPECIFICATION.md) section 3 (command explanations, examples, privilege levels, troubleshooting, directions to XPM). The manual and `xlin help` list the same commands (tested).
3. `xlin --version`, `xlin help`, `xlin system info`, `xlin hardware info`, `xlin user info`, `xlin service list`, `xlin process list`, `xlin security status` and `xlin doctor` run on a stock Ubuntu CI runner and inside the live ISO, reading real system data (no simulated values). The SUS/SUR commands need the root helper and PAM, so they are tested only inside the booted ISO (and by hand on a sandbox as root); on the CI runner they are tested for usage errors, exit 4 without the helper, and the prompt.
4. Every data command has `--json`; the JSON is validated against a schema in tests.
5. `NO_COLOR`, non-TTY output and `--color never` produce no escape codes (tested).
6. No command writes to the system; a test runs the binary as an unprivileged user.
7. `cargo fmt --check`, `cargo clippy -D warnings`, `cargo test` and the licence check pass in CI.
8. No package-management verb exists in `xlin`: `xlin install`, `xlin remove`, `xlin pkg` exit 2 with a pointer to `xpm` (tested). No standard shell or file command is implemented in `xlin`.
9. Existing `Repository checks` and `Live ISO` workflows stay green.
10. Documentation is updated to match the implemented behaviour; unimplemented features remain marked Proposed.

## 7. How the XlinOS v1.0.0 product criteria are tested

The requirements P1 to P13 are in [ROADMAP.md](ROADMAP.md) ("XlinOS v1.0.0 product acceptance criteria"). They are **not** part of Stage 1 and none is tested today. Test method:

| Requirement | Method | Where |
|---|---|---|
| P1 boot | QEMU + OVMF boot of the release disk image; success marker on the serial console; no failed units | CI (extends `tests/boot-live-iso.sh`) |
| P2, P3 login and Bash | a scripted serial-console session (`expect`-style, or a small Python driver) logs in with a test user and runs commands | CI |
| P4 to P8 utilities, files, editing, accounts, processes | the same session runs a fixed script: create, copy, move and delete files, edit a file with the editor in batch mode, create a user, check permissions between two users, start and stop a test systemd unit, reboot and power off | CI |
| P9 networking | QEMU user-mode networking: DHCP address, DNS lookup, HTTPS fetch from a local test server; Wi-Fi on the laptop only | CI; laptop by the maintainer |
| P10 Xlin CLI | the Stage 1 tests, executed inside the booted image | CI |
| P11 XPM | install, remove, tamper and unsigned-package tests against a local signed repository | CI |
| P12 security baseline | tests in [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) section 9 for the shipped privilege levels; a check that no default password or autologin exists in the release image | CI |
| P13 release hygiene | checklist in [DEVELOPMENT.md](DEVELOPMENT.md) section 7 | review |
| Real hardware | `xlinos-hwreport`, manual checklist from the kernel's `docs/PHYSICAL-TEST-PLAN.md` | maintainer on the Dell Latitude 7390 |

A requirement without a recorded test result is reported as untested, never as met.

## 8. Source-built base (Stage 5, X3a)

Workflow `.github/workflows/base-x3a.yml` (runs on pull requests that touch `base/`, and manually) builds the LFS 13.1 (systemd) cross toolchain and temporary tools on an Ubuntu runner and then runs `base/scripts/smoke-x3a.sh`. Pass criteria: every source matches its LFS MD5 (and its SHA-256 where pinned), the glibc sanity checks of the book pass, every stage completes, and the smoke test compiles and runs a C and a C++ program inside the new tree. This is not a boot test; nothing in X3a is booted. See [`base/README.md`](../base/README.md) for what is and is not pinned.

Workflow `.github/workflows/base-x3b1.yml` (X3b-1) takes the X3a result, enters it with `chroot`, builds LFS chapter 7 and chapter 8 up to the final GCC, and runs `base/scripts/smoke-x3b1.sh` inside the chroot. Pass criteria: every stage completes, the final-toolchain sanity checks of the book pass, and the smoke test passes. **Package test suites are not run.** The chroot needs root (`sudo`), which the CI runner provides; it is not a boot test.

Workflow `.github/workflows/base-x3b2.yml` (X3b-2) runs three chained jobs, each cached and rebuilt only when its inputs change (X3a, then X3b-1, then X3b-2, each with its own 6 h limit). The last job builds the rest of LFS chapter 8 (Ncurses to E2fsprogs, including OpenSSL, Python, systemd and D-Bus), strips and cleans up, and runs `base/scripts/smoke-x3b2.sh` inside the chroot. Pass criteria: every stage completes and the smoke test passes (tool and library checks, systemd binaries start and `systemd-analyze verify` accepts a unit, no `.la` files, no cross-toolchain leftovers, no unresolved shared libraries, root locked). **Package test suites are not run.** There is no kernel yet; nothing is booted.

Workflow `.github/workflows/base-x3b3.yml` (X3b-3) runs X3a, X3b-1 and X3b-2 as cached jobs and then a fourth job that downloads the pinned Xlin kernel package, verifies it against `kernel/xlin-pin.env`, installs its modules and a small configuration into the X3b-2 result, makes an ext4 root image (`base/build-x3b3.sh`) and boots it with `xlin-run` in QEMU + OVMF (`base/scripts/boot-x3b3.sh`). Pass criterion: the serial log contains `XLINOS-X3B3: DONE failures=0`, printed by the in-image self-test (kernel version, systemd as PID 1, system state `running`, network address, tools, the U8 interface test). It is a virtual-machine boot only (kernel handed to QEMU by `xlin-run`; no hardware). **Package test suites are not run.**

The `x3c` job of the same workflow builds a GPT disk (`base/build-x3c.sh`: EFI system partition with a standalone GRUB, ext4 root) and boots it with QEMU + OVMF without passing a kernel (`base/scripts/boot-x3c.sh`). Pass criterion: `XLINOS-X3B3: DONE failures=0` and the check that `/sys/firmware/efi` exists, plus checks that root is a partition of a GPT disk selected by PARTUUID and the EFI partition is mounted at `/boot/efi`. Virtual machine only; no Secure Boot; no hardware.

Job `x4a` of `base-x3b3.yml` (step X4a) builds Linux-PAM and rebuilds shadow with PAM on top of the X3b-2 result (`base/build-x4a.sh`); the x3b3 and x3c boot jobs use its result. The in-image self-test then checks PAM with a throwaway account. Pass criterion unchanged: `XLINOS-X3B3: DONE failures=0`.

Step X4c adds the first-boot gate; the x3c job boots the disk twice and drives the setup and login over the serial console (`base/scripts/boot-x4c.py`, lines `XLINOS-X4C:`, pass criterion `DONE failures=0`).

Job `x4b` builds `xlin` and `xlin-privd` (release); the x3b3 and x3c jobs install them into the X4a result with `base/build-x4b.sh` and the self-test then runs the SUS/SUR tests, including the protection of `sur` and of the last administrator.
