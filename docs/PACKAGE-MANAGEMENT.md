<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Package management (XPM)

Status: **The native XPM implementation exists in the separate [Axion-Co/XLIN repository](https://github.com/Axion-Co/XLIN/tree/main/xpm). The unified multi-source XPM described here is the product direction; external backend integration is not yet implemented.**

The canonical XlinOS-facing plan is [XPM-PRODUCT-PLAN.md](XPM-PRODUCT-PLAN.md). The historical pacman-derived implementation notes are in [XPM-DESIGN.md](XPM-DESIGN.md) and the XPM source repository.

## 1. Product rule

XPM is the one user-facing interface for installing, removing, searching, querying, updating and upgrading software. Users should not need to choose between separate package-manager commands for ordinary tasks.

Examples of the intended interface:

    xpm install firefox
    xpm ins firefox
    xpm -ins firefox
    xpm remove firefox
    xpm search firefox
    xpm info firefox
    xpm update
    xpm upgrade

The exact command grammar and aliases must be specified and tested before release. The Xlin CLI (xlin) remains a separate system-management tool and must not grow package-management verbs.

## 2. Source strategy

- **Xlin Official:** native XlinOS components, system tools, drivers and services.
- **Nixpkgs:** broad software coverage, especially CLI, developer tools, libraries and general applications.
- **Flathub:** primary source for graphical desktop applications.
- **Other approved sources:** evaluated selectively for specific gaps.

Nixpkgs and Flathub serve different purposes. Keep Flathub; do not replace it simply to add another source.

## 3. Architecture direction

XPM should become a coordinator with backend adapters. The existing pacman-derived XPM engine may serve as the native Xlin package backend; it is not a replacement for Nix or Flatpak internals.

Each backend must retain its native dependency, transaction and trust mechanisms. XPM is responsible for a consistent user experience, application identity resolution, compatibility checks, source selection, clear transaction previews, installed-backend ownership and useful diagnostics.

A reviewed architecture decision is required before implementation of the coordinator. Preserve the existing XPM source attribution, GPL-2.0-or-later obligations, format rename records and tests.

## 4. Security and privilege

- Xlin repository metadata/package lists and packages must be signed and verified by default.
- Reject unsigned, altered, invalidly signed or unknown-signer Xlin packages and metadata. Never silently fall back to unsigned installation.
- External sources have different trust systems; use and report each backend's own verification rather than pretending Xlin signatures authenticate them.
- Read-only operations should be unprivileged. Modifying operations must use the approved XlinOS privilege path (sur/SUS/SUR).
- Production signing keys are maintainer-controlled and created offline; CI uses throwaway keys only.
- Test recovery, conflicts, interruption and transaction integrity before release.

## 5. Integration order

1. Finish native XPM integration with sur and a real XlinOS repository/keyring.
2. Test signed install/remove/update workflows inside a booted XlinOS VM.
3. Complete native dependency, conflict, upgrade, installed-state and recovery behavior.
4. Define the coordinator/backend contract and application identity model.
5. Add Flathub and Nixpkgs adapters one at a time, with XlinOS compatibility tests.
6. Add other ecosystems only when a demonstrated need justifies them.

See [XPM-PRODUCT-PLAN.md](XPM-PRODUCT-PLAN.md) for detailed responsibilities, resolution flow, gaming integration and current evidence gaps.
