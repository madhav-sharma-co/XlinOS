<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XPM design (Stage 4, design part)

Status: **XPM now lives in the `Axion-Co/XLIN` repository (folder `xpm/`), which holds all Xlin products. X0 (pinned pacman 7.1.0 source), X1 (unmodified build and upstream tests in CI) and X2 (rename to `xpm`, branding removed) are merged there. This page is the original design and is kept for the decisions it records; the current design notes are in `xpm/docs/` in that repository.**

Original status: design only. This document turns [PACKAGE-MANAGEMENT.md](PACKAGE-MANAGEMENT.md) (option A, a renamed fork of pacman) into a plan that can be executed once the source is available. Nothing here claims that XPM works.

## 1. Decisions and open points

| # | Item | State |
|---|---|---|
| U2a | Base: fork of pacman (libalpm, makepkg), renamed `xpm` | Working assumption (maintainer proposal 2026-12-06) |
| U2b | Where the code lives | **Decided 2026-12-12: `Axion-Co/XLIN`, folder `xpm/`.** The owner had asked for a subfolder in `Axion-Co/XLIN`. The session cannot push there (the Claude GitHub App is not installed for that organisation). Until that is fixed, only this design is kept in `XlinOS`. The fork must stay in one place, separate from the MIT OR Apache-2.0 Rust code |
| U2c | Source acquisition | The session cannot reach `gitlab.archlinux.org` or `sources.archlinux.org` (HTTP 403). The owner must attach the official release tarball or allow those hosts. Not circumvented |
| U2d | Package file name and format | Open: keep `.pkg.tar.zst` semantics internally, expose `.xpkg.tar.zst`; build recipe `XBUILD` (from ADR-0001) |
| U2e | Rollback of transactions | Open (snapshot method) |

## 2. Milestones and exit evidence

| Milestone | Work | Exit evidence |
|---|---|---|
| X0 | Pin the pacman release by URL, SHA-256 and upstream signature; keep the pristine tarball hash recorded | CI downloads or receives it, verifies the hash, unpacks it |
| X1 | Build unmodified in CI (meson), run its own test suite | green CI with the unmodified suite |
| X2 | Rename to `xpm`: binaries, libraries, config paths, messages, man pages; keep licence and attribution notices; mark changed files | suite still green; a search proves no upstream product name remains outside licence, attribution and changelog text; the rename map is committed |

## 3. Rename rules

- Keep: copyright and licence notices (GPL-2.0-or-later), authorship, and the statement that XPM is derived from pacman. Renaming does not remove authorship.
- Change: program, library and header names, default paths (`/etc/xpm.conf`, `/var/lib/xpm`, `/var/cache/xpm`), user-visible text, man pages, environment variables.
- Never silently: every changed file is listed in a `CHANGES` file; patches are small and reviewable against the pinned tarball.
- Source of every shipped binary is published with it.

## 4. Integration

- `xpm` is a separate program, never linked into `xlin`. `xlin` keeps exiting with 2 for package verbs and pointing to `xpm`.
- Modifying commands need **SUS** through the existing helper (the helper runs the package manager as root, so package scripts run as root; repositories and trusted keys are set up in root-owned files, which only SUR can change). The helper has four operations (install, remove, update, upgrade) with checked package names and no other options. Read commands are unprivileged.
- Signing: package and database signatures are mandatory; the XlinOS keyring is created offline by the maintainer, never by CI.

## 5. Test plan (to run once code exists)

1. Unmodified suite green (X1) and after rename (X2).
2. In a VM: install a signed test package; an unsigned or tampered package is refused; remove; upgrade; file conflict is reported.
3. Branding search over the tree as a CI check with an allowlist limited to notice files.
4. Licence check: notices present, `CHANGES` complete, source archive matches the binary.

## 6. What is needed from the owner

Either attach the pacman release tarball (preferred) or allow `gitlab.archlinux.org` and `sources.archlinux.org`; and install the Claude GitHub App for `Axion-Co` (or confirm that XPM stays in `XlinOS` for now).
