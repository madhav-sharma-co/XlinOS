<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Development guidelines

Complements [CONTRIBUTING.md](../CONTRIBUTING.md) (project boundaries and engineering expectations), which remains in force. This file adds workflow, licensing, versioning and release rules.

## 1. Workflow

- Work on a topic branch, never on `main`. Branch names: `stage-N/<topic>`, `feat/<topic>`, `fix/<topic>`, `docs/<topic>`.
- One focused change per pull request. A pull request that touches the kernel pin, the CLI and the ISO at once is split.
- `main` is protected by convention: nobody pushes to it directly; every change arrives through a reviewed pull request that the maintainer merges. Automation and AI assistants open pull requests but never merge them.
- No force-push, no history rewriting, no deleting other people's branches. Existing branches and open pull requests are preserved until the maintainer decides.
- Commits: imperative subject up to about 72 characters, with the reason in the body. Conventional prefixes (`docs:`, `feat:`, `fix:`, `ci:`, `test:`, `chore:`) are used already in this repository history and continue.
- Every claim of "works" is backed by a command that was run, in a stated environment. If something was not tested, the pull request says so.

## 2. Architecture decisions

Significant choices get a short ADR in `docs/decisions/` (the README and CONTRIBUTING already require this). ADR-0001 is open as PR #9 under the name `docs/ADR-0001-lfs-base-and-xpm.md`; its location and name are the maintainer's call and are not changed here. Statuses: proposed, accepted, superseded.

## 3. Coding standards

**Rust (CLI, from Stage 1).**

- Stable toolchain pinned in `rust-toolchain.toml`; edition 2021 or later.
- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings` and `cargo test` must pass.
- `#![forbid(unsafe_code)]` in both crates unless a documented, reviewed exception exists (for example a libc call with no safe wrapper).
- Minimal dependencies: every added crate is justified in the PR, has a compatible licence and an active maintainer; prefer the standard library. No async runtime or HTTP client in the 0.1 CLI.
- Errors are typed; no `unwrap`/`expect` on data that comes from the system.
- Public output (human text and JSON) is covered by golden tests.

**Shell.** `bash`, `set -euo pipefail`, quoted expansions, `shellcheck` clean where available, fail with a message on missing prerequisites (as the existing scripts do).

**Documentation.** Markdown, SPDX header, relative links, honest status marks (implemented / proposed / unresolved).

## 4. Testing policy

See [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md). Summary: unit tests with hermetic fixtures, integration tests on a plain Linux runner, boot tests in QEMU + OVMF, hardware tests only by the maintainer on the real laptop and reported as such.

## 5. Licensing

Policy (existing, in [LICENSING.md](LICENSING.md)): documentation is `CC-BY-4.0`; original software is licensed file by file with SPDX identifiers; third-party code keeps its licence; component licences are never replaced by the repository's own.

Stage 0 findings:

- The repository has **no `LICENSE` file** and no `LICENSES/` directory, and this stays so: no project-wide licence is added or implied without the maintainer's authorisation. Existing scripts keep their `GPL-3.0-or-later` SPDX tags unchanged.
- **Recommendation (subject to maintainer approval, U1): original Rust components (`xlin-core`, `xlin`) are licensed `MIT OR Apache-2.0`.** Reasons: it is the common dual licence of the Rust ecosystem, lets other XlinOS components and third parties reuse `xlin-core`, and the Apache-2.0 option adds an explicit patent grant. `Cargo.toml` would carry `license = "MIT OR Apache-2.0"`, each file an SPDX header, and the two licence texts would be added next to the crates (`crates/LICENSE-MIT`, `crates/LICENSE-APACHE`) in the Stage 1 pull request, after approval. Until approval no Rust file is merged.
- The recommendation covers only **original** Rust code. Third-party crates keep their own licences; a licence check in CI allows only licences compatible with the chosen terms and records every dependency's licence in the SBOM.
- Documentation stays `CC-BY-4.0`. This change does not relicense it.
- Anything derived from pacman (XPM) must remain `GPL-2.0-or-later` with upstream notices intact. `xlin` talks to XPM only as a separate program (command line and JSON), never by linking `libxpm`, so the GPL obligations of XPM do not spread to the permissive Rust code, and GPL-2.0-only and GPL-3.0-or-later code are never combined in one work. Likewise `xlin` calls mature upstream tools (systemd, util-linux and so on) as separate programs or through stable interfaces and does not copy their code.
- Axion Co. claims copyright only in files it owns. Upstream components (the Linux kernel, GNU tools, systemd, pacman, firmware) are never presented as Axion Co. work; their licences, copyright notices and attributions are preserved in every image and release.
- Kernel-derived files (none in this repository) would stay `GPL-2.0-only`.
- Each release ships licence texts, notices, a package inventory and an SBOM.

## 6. Versioning

| Thing | Scheme | Now |
|---|---|---|
| XlinOS | `MAJOR.MINOR.PATCH` (semantic versioning applied to the OS as a whole: major = incompatible change to documented interfaces) | none released; target `1.0.0` |
| Xlin kernel | owned by the Xlin repository (`v1.0.0`, release `6.18.64-xlin`) | pinned by commit |
| `xlin` CLI and `xlin-core` | same version number as the OS in 1.0, pre-1.0 uses `0.x` for the CLI crates (`0.1.0` first) | none |
| XPM | its own version, upstream version recorded in `NOTICE` | none |
| Compatibility record | `kernel/xlin-pin.env` (later `kernel/xlin-release.env`) states exactly which Xlin release an XlinOS version builds on | exists, experimental |

Tags are `vMAJOR.MINOR.PATCH`, created by the maintainer on a commit whose CI is green. Pre-releases use `-alpha.N`, `-beta.N`, `-rc.N`. "1.0.0" is not tagged until the acceptance criteria in [ROADMAP.md](ROADMAP.md) for that release are met.

## 7. Release guidelines

1. Release from a tagged commit; the artifacts are the ones CI built for that commit (never a local build).
2. Pin kernel (release asset, checksum, later signature), base sources and firmware; record them in the build info.
3. Publish checksums and, once the maintainer's key exists, a detached signature made offline.
4. Attach an SBOM, the package list and licence notices; state the tested environments and the untested ones.
5. Never overwrite a published asset; issue a new version.
6. Test images are not releases. The live ISO stays a private CI artifact until the maintainer says otherwise.
7. Releases are approved and published by the maintainer only.

## 8. What assistants and contributors must not do

Merge or close pull requests, push to `main`, rewrite history, add secrets, disable verification, claim untested behaviour, copy kernel source into this repository, or add a second package manager.
