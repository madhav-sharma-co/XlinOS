<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XPM design history and implementation notes

Status: **Historical design note for the native XPM implementation.** The XPM source lives in [Axion-Co/XLIN, xpm/](https://github.com/Axion-Co/XLIN/tree/main/xpm). X0 (pinned pacman 7.1.0 source), X1 (unmodified build and upstream tests), X2 (rename to xpm), Xlin-specific package-format/library rename and a throwaway-key signed-package test have corresponding merged work in that repository. Consult the source repository and its CI for current implementation evidence.

This file preserves the original design history for the pacman-derived native package engine. It is **not** the complete product architecture for XPM's planned unified multi-source interface. The current XlinOS product direction is [XPM-PRODUCT-PLAN.md](XPM-PRODUCT-PLAN.md).

## 1. Native engine decisions

- The native XPM implementation is derived from pacman 7.1.0.
- It remains GPL-2.0-or-later; upstream copyright, authorship, notices and the derivation statement must be preserved.
- Xlin-specific package formats and library naming are maintained in the XLIN repository. Arch packages are not automatically Xlin packages.
- Every change to upstream-derived code must be recorded and reviewable.
- The native engine may serve as the Xlin Official package backend in the future multi-source architecture. That coordinator/backend boundary still requires a reviewed design decision.

## 2. Native package security

- Xlin native packages and repository metadata/package lists must be signed and verified.
- Missing, invalid, altered or untrusted signatures must cause refusal.
- Production keys are controlled offline by the maintainer; throwaway keys are for automated tests only.
- Modifying operations must integrate with the XlinOS privilege model; read-only operations remain unprivileged.
- Preserve package source, licence and build provenance for release inventory and SBOM generation.

## 3. Original milestones

| Milestone | Work |
|---|---|
| X0 | Pin the pacman release and record source identity and checksum |
| X1 | Build the unmodified upstream source and run its test suite |
| X2 | Rename the program, paths, library and user-facing branding while preserving notices |
| X3 | Apply Xlin package metadata and format names; keep the transformation reproducible |
| X4 | Exercise signed package installation with throwaway test keys |

The source repository is the source of truth for which milestones are merged and which tests pass. This historical list does not assert that XPM is ready for production use on XlinOS.

## 4. Remaining XlinOS integration work

See [XPM-PRODUCT-PLAN.md](XPM-PRODUCT-PLAN.md). In summary:
- Connect sur to XPM operations through the approved privilege boundary.
- Provision a real XlinOS repository and maintainer-controlled production keyring.
- Verify signed package metadata and packages from inside a booted XlinOS VM.
- Complete install, remove, update, upgrade, conflict, interruption and recovery tests.
- Decide how the native package engine is exposed behind a coordinator that can dispatch to Nixpkgs, Flathub and later approved backends.

Do not weaken signature enforcement, discard the existing native implementation or attempt to replace Nix/Flatpak internals.
