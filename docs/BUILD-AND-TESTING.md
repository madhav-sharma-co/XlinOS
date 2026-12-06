<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Build and testing

Status key: **Exists** (in `main`, runs in CI) or **Planned** (a requirement for a later stage).

## 1. What builds today

| Target | How | Where it runs | Status |
|---|---|---|---|
| Repository self-test | `bash tests/repository-selftest.sh` | any shell with `bash` and `grep` | Exists |
| Kernel package verification | `scripts/verify-kernel-package.sh DOWNLOAD_DIR OUT_DIR` against `kernel/xlin-pin.env` | CI (needs `zstd`) | Exists |
| Live ISO (Arch userspace + Xlin kernel) | `scripts/build-live-iso.sh KERNEL_PKG_DIR OUT_DIR` as root inside an `archlinux` container with `arch-install-scripts squashfs-tools libisoburn mtools dosfstools zstd bc` | CI job `live-iso` (privileged Docker) | Exists |
| UEFI boot self-test | `tests/boot-live-iso.sh ISO LOG` (QEMU + OVMF, passes only on `XLINOS-SELFTEST: DONE failures=0`) | CI | Exists |
| Rust CLI | `cargo build --release -p xlin-cli` | CI | Planned (Stage 1) |
| Source-built base | scripted LFS-method build | CI | Planned (ADR-0001 X3) |

## 2. Test layers

| Layer | What it proves | Tooling | Status |
|---|---|---|---|
| Static repository checks | required files exist; contract strings present | `tests/repository-selftest.sh` | Exists |
| Documentation checks | relative links resolve; SPDX header present; Markdown lints | `tests/docs-check.sh` (Stage 0 adds it) | Added in this change |
| Unit tests | `xlin-core` logic against fixture trees | `cargo test` | Planned |
| Output golden tests | human and JSON output, colour on and off | `cargo test` | Planned |
| Integration (generic Linux) | the real `xlin` binary on a stock CI runner | GitHub Actions `ubuntu-24.04` | Planned |
| Integration (XlinOS image) | `xlin` inside the booted ISO | extend `xlinos-selftest` | Planned |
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
- Third-party actions are pinned by major version today; pin by commit SHA before the first release (**Planned**).
- Artifacts keep short retention; images are never published automatically.
- A failing gate is never loosened to get a green run; the cause is explained in the pull request.
- Stage 1 adds one workflow for the Rust crates (`fmt`, `clippy`, `test`, licence check) that runs on pull requests and on `main`.

## 5. Reproducibility

Pin every input (kernel release and checksum, package sources, tool versions), record them in the build info (`BUILD-INFO.txt` already records the kernel, source pin, package count and image hash), and avoid host modification. The Arch-based ISO is **not** reproducible bit for bit (rolling Arch repositories); that is a known property of the test environment and a reason for the source-built base. Reproducibility of the future base is an acceptance criterion of ADR-0001 X3.

## 6. Acceptance criteria: first development milestone (Stage 1 "CLI 0.1 foundation")

All must hold, with evidence recorded in the pull request.

1. `crates/xlin-core` and `crates/xlin-cli` exist; `cargo build --release` produces an executable named `xlin`.
2. `xlin --version`, `xlin system show`, `xlin system kernel`, `xlin hardware show`, `xlin security status`, `xlin service status`, `xlin user list`, `xlin diagnose` run on a stock Ubuntu CI runner and inside the live ISO, reading real system data (no simulated values).
3. Every command has `--json`; JSON is validated against a schema in tests.
4. `NO_COLOR`, non-TTY output and `--color never` produce no escape codes (tested).
5. No command writes to the system; a test checks that the binary needs no privilege (runs as an unprivileged user).
6. `cargo fmt --check`, `cargo clippy -D warnings`, `cargo test` and the licence check pass in CI.
7. No package-management verb exists in `xlin` (tested: `xlin pkg` and `xlin install` exit 2 with a pointer to `xpm`).
8. Existing `Repository checks` and `Live ISO` workflows stay green.
9. Documentation (CLI specification) is updated to match the implemented behaviour; unimplemented features remain marked Proposed.
