<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Package management (XPM)

Status: **Proposed. XPM does not exist yet and is not part of Stage 0 or Stage 1.** This document fixes the boundary with the Xlin CLI and records the options. The ADR proposing the implementation is open as PR #9 and is not modified here.

The implementation plan is in [XPM-DESIGN.md](XPM-DESIGN.md). The XPM source is in the `Axion-Co/XLIN` repository, folder `xpm/` (renamed pacman 7.1.0 at milestone X2).

## 1. Rule

`xpm` is the only interface for installing, removing, searching, querying, updating and upgrading packages, managing repositories and resolving dependencies. `xlin` has no package verbs and no second package manager exists inside it. The Arch `pacman` used by the live test ISO is a build-time tool of the test environment; it is not an XlinOS interface.

## 2. Responsibilities

| Area | Commands (illustrative, not final) |
|---|---|
| Install and remove | `xpm install NAME`, `xpm remove NAME` |
| Search and information | `xpm search TEXT`, `xpm info NAME`, `xpm files NAME` |
| Repositories | `xpm repo list`, `xpm repo add`, `xpm repo remove` |
| Update and upgrade | `xpm update`, `xpm upgrade` |
| Dependencies | solved automatically; `xpm why NAME`, `xpm orphans` |
| Integrity | signature check on every package and database; `xpm doctor` |
| Build | `xpm-build` (a recipe-to-package tool) |

Privilege: modifying commands need SUS ([SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md)); read commands are unprivileged.

## 3. Integration with `xlin`

- `xlin` may show package facts only by calling a **read-only** XPM query interface (JSON output). Until that exists, `xlin` shows nothing about packages.
- The `xlin` manual (running `xlin` with no arguments) has a section directing users to `xpm` for install, remove, search, information, update, upgrade and repositories, and says plainly whether `xpm` is available in that version. Any package-related command typed into `xlin` exits with code 2 and points to `xpm`.
- `xpm` is a separate program, never linked into `xlin`: this keeps XPM's GPL obligations separate from the permissive Rust code.
- XPM ships hooks, not `xlin`: if XlinOS needs post-install actions (for example reloading a service), the package declares them and XPM runs them.
- XDE's future Store is a front end for XPM, never a parallel installer.

## 4. Options for the implementation

| Option | For | Against | Status |
|---|---|---|---|
| A. Fork pacman (libalpm, makepkg), rename to `xpm`, rebrand (ADR-0001, PR #9) | mature solver, signing, hooks, proven; small effort | GPL-2.0-or-later: source must stay open, notices kept; carries pacman's format semantics; renaming does not remove authorship | **Proposed by the maintainer 2026-12-06** |
| B. Write a new package manager in Rust | full control, memory safety | large, slow, high risk of dependency-solver and security bugs; against the "do not reinvent mature components" rule | Not recommended |
| C. Wrap an existing manager under the `xpm` name | fastest | the wrapped tool's name and behaviour leak; hard to meet the "no foreign branding" rule | Not recommended |

This document follows **A** as the working assumption because the maintainer proposed it, and flags U2 (separate repository or not) as open. If A is approved, ADR-0001's milestones X0 to X7 apply. The rename map, the `XBUILD`/`.xpkg.tar.zst` open points and the licence obligations (keep notices, mark changes, ship source) stay as written in the ADR.

## 5. Package format and repository requirements (proposed)

- Signed packages and signed repository databases; an XlinOS keyring created offline by the maintainer (never by CI).
- Reproducible packages (fixed timestamps and ordering) with recorded build info.
- Every package records licence expression, source URL and checksum, to feed the SBOM and [LICENSING.md](LICENSING.md).
- Atomic transactions with a rollback story (unresolved: snapshot method).
- Version pinning for the base system in each XlinOS release.

## 6. Dependencies on other work

XPM needs: the source-built base (X3) to be useful as the system's own manager; the SUS model (S1, S8) for privileged use; the XlinOS keyring (S10). Until then the live ISO is assembled with Arch's `pacstrap` at image build time only.

## 7. Acceptance criteria (for the first XPM milestone, not for Stage 0)

1. The pinned upstream source builds in CI and its own test suite passes unmodified (ADR X1).
2. After renaming, the test suite is still green and a search proves no upstream branding remains outside licence and attribution notices (ADR X2).
3. `xpm install` of a signed test package works in a VM; an unsigned or tampered package is refused.
4. The licence notice, the changed-files markers and the complete corresponding source are published with every binary.
