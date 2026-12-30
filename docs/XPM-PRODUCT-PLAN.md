<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XPM product and integration plan

Status: **Product direction agreed; unified multi-source integration is planned, not implemented by this document.** The XPM implementation is maintained in [Axion-Co/XLIN, xpm/](https://github.com/Axion-Co/XLIN/tree/main/xpm). This document records the XlinOS-facing product direction and the work required to make it real.

## 1. Product goal

XPM is the single user-facing software-management interface for XlinOS.

A user should not need to understand which repository or package technology provides an application. XPM should discover suitable candidates, explain the source and trust model, resolve compatibility, and delegate the operation to the appropriate package backend.

Examples of the intended user experience:

    xpm install firefox
    xpm ins firefox
    xpm -ins firefox
    xpm remove firefox
    xpm search firefox
    xpm info firefox
    xpm update
    xpm upgrade
    xpm list
    xpm sources

install is the canonical command; ins and -ins are proposed aliases. The exact command grammar and alias policy must be specified and tested before release.

Advanced users may explicitly select a source:

    xpm install firefox --source flathub
    xpm install ripgrep --source nixpkgs
    xpm install xlin-example-tool --source xlin

The default path should remain simple. Source selection, backend names and package-format details are advanced controls, not mandatory knowledge for ordinary users.

## 2. Source strategy

The initial source strategy agreed in product discussions is:

| Source | Intended role |
|---|---|
| Xlin Official | XlinOS system components, XlinOS-specific tools, drivers/services and packages maintained for XlinOS |
| Nixpkgs | Broad Linux software coverage, especially command-line tools, developer tools, libraries and general-purpose packages |
| Flathub | Default catalogue for many graphical desktop applications and their runtimes |
| Other approved sources | Added selectively when they fill a real gap; not enabled indiscriminately |

Keep Flathub as the primary GUI-app source; do not replace it merely for the sake of adding another ecosystem. Nixpkgs and Flathub serve different use cases and should coexist.

Potential later integrations include Steam, OCI/container registries, language-specific registries (npm, PyPI, crates.io, Maven, NuGet, RubyGems), AppImage catalogues, firmware delivery through fwupd/LVFS and verified vendor sources. These are candidates for evaluation, not a commitment to ship all of them. AppImage is a packaging format rather than a package repository; firmware distribution is a distinct system workflow.

## 3. Architecture: XPM coordinator plus backend adapters

Separate the user-facing XPM experience from the package technology that actually performs each operation.

### XPM coordinator responsibilities

- Parse commands and maintain one consistent user experience.
- Search enabled source metadata and discover candidates.
- Map results to canonical application/package identities; avoid confusing unrelated packages with the same name.
- Resolve ambiguity and allow an explicit source override.
- Evaluate architecture, OS version, required libraries/runtimes, desktop integration and hardware requirements.
- Compare version, publisher, source trust, permissions, dependencies and maintenance state.
- Explain the planned transaction before privileged changes.
- Dispatch to the correct backend adapter.
- Track installed applications and their owning backend so removal and updates go to the correct place.
- Report errors clearly and support diagnostics.

### Backend adapter responsibilities

Adapters translate XPM operations into the native interfaces of the supported ecosystem. Examples include:
- Xlin native packages through the existing XPM package engine.
- Nix packages through Nix.
- Flatpak applications through Flatpak.
- Future Steam, container or language-registry integrations through their supported tools.

Do not reimplement Nix, Flatpak, Steam or every language package manager inside XPM. Use their supported interfaces and let each backend retain responsibility for its own dependency and transaction model.

### Important relationship to the current XPM code

The existing XPM implementation in Axion-Co/XLIN/xpm/ is a renamed derivative of pacman 7.1.0, with Xlin-specific package metadata and formats. Preserve its source attribution, GPL-2.0-or-later obligations, change records and existing tests.

The existing pacman-derived engine may serve as the **native Xlin package backend**. It must not be assumed to be a universal replacement for Nix, Flatpak or other package technologies. The architecture needs a reviewed design decision on how the coordinator and native engine are separated, including process boundaries, library/API boundaries, configuration and installed-package ownership. Do not make a rushed rewrite or discard the working signed-package implementation.

## 4. Candidate resolution flow

For a command such as xpm install firefox:

1. Search enabled source indexes for candidates.
2. Resolve candidates to the same canonical application identity; separate unrelated name collisions.
3. Check architecture, XlinOS version, dependencies, runtime, desktop and hardware requirements.
4. Validate source metadata and package authenticity using that source's trust mechanism.
5. Compare compatible candidates and apply documented source-selection policy.
6. If the result is ambiguous or has materially different permissions/trust, ask the user or show a clear choice.
7. Present package, source, publisher, version, permissions, dependencies and disk impact.
8. Obtain required authorization through the XlinOS privilege model.
9. Invoke the selected backend and verify the result.
10. Record the backend/source ownership so later update and removal operations are routed correctly.

Do not promise that every package in an upstream repository runs on XlinOS. Compatibility must be classified and tested; availability in a catalogue is not certification.

## 5. Trust and security

Trust is a core XPM requirement, not a convenience option.

### Xlin native repository

- Require signed repository metadata/package lists and signed packages by default.
- Verify signatures against an explicitly provisioned XlinOS trust store.
- Reject missing signatures, unknown signers, invalid signatures, altered metadata and tampered packages.
- The production signing key must be created and controlled offline by the maintainer; CI must use throwaway test keys only.
- Never silently fall back to unsigned packages or unsigned repository metadata.

### External backends

Nix, Flatpak, Steam and other sources have different trust and signing systems. XPM must invoke and report each backend's native verification model; a successful Xlin signature check does not authenticate a Flatpak or Nix package. Show the source and publisher, and document what is and is not verified.

### Privilege boundary

- Read-only search and information commands should not need administrator privileges.
- Modifying operations must use the approved XlinOS privilege path (sur/SUS/SUR) and least privilege.
- Do not run arbitrary repository hooks or package scripts without a documented, reviewed trust boundary.
- Preserve atomicity, interruption handling, conflict detection and a tested recovery/rollback strategy.
- Never disable verification to make an installation succeed.

## 6. Gaming integration example

Gaming is an optional setup recommendation, not part of the minimal base installation.

A recommended gaming setup may include Steam, Steam-managed Proton compatibility tools, MangoHud, Vulkan support and other hardware-appropriate components. Gamescope can be an optional selection. XPM should check GPU/driver/Vulkan requirements and 32-bit library needs before proposing the relevant packages.

Do not assume Proton is always a standalone package that must be installed separately: integrate with Steam's supported Proton management and make the selected compatibility tool clear to the user. Do not promise all Windows games or anti-cheat configurations will work.

## 7. Current implementation evidence and gaps

The XPM source repository currently documents the pacman 7.1.0 pin/build/rename work and a signed-package test using throwaway keys. Relevant merged work in [Axion-Co/XLIN](https://github.com/Axion-Co/XLIN):
- [PR #1 — X0/X1 source pin and upstream build](https://github.com/Axion-Co/XLIN/pull/1)
- [PR #2 — X2 rename to XPM](https://github.com/Axion-Co/XLIN/pull/2)
- [PR #3 — Xlin package formats and library rename](https://github.com/Axion-Co/XLIN/pull/3)
- [PR #4 — signed-package test with throwaway keys](https://github.com/Axion-Co/XLIN/pull/4)

The maintainer has additionally reported later local/test-machine and XlinOS checks, including rejection of unsigned or altered packages and unsigned package lists. Treat those as maintainer-reported progress until the exact test scripts, logs and merged source are located and recorded in the repository. Do not claim a CI or physical-hardware pass without evidence.

Known integration work from the latest project discussion:
- Connect sur to invoke XPM modification operations through the approved privilege boundary.
- Establish the real XlinOS package repository and production signing/key-management process.
- Test signed repository metadata/package installation from inside a booted XlinOS image.
- Test install, remove, update, upgrade, dependency resolution, conflicts, interruption and recovery in a VM.
- Decide and document the coordinator/backend architecture without weakening the native XPM signing guarantees.
- Add Nix and Flatpak adapters only after the core XlinOS package workflow is dependable.
- Add installed-package ownership tracking so XPM never removes or updates an application through the wrong backend.

## 8. Suggested implementation sequence

1. **Finish native XPM integration:** establish the repository/keyring test fixture, connect sur, and make signed install/remove work inside a booted XlinOS VM.
2. **Complete native lifecycle:** update/upgrade, dependency and conflict handling, failure recovery and installed-package records.
3. **Define the coordinator contract:** stable internal package identity, backend interface, transaction plan/result model, trust reporting and source selection.
4. **Add one external backend at a time:** prioritize Flathub for graphical apps and Nixpkgs for general/CLI/developer software; validate each on XlinOS.
5. **Add source resolution and UX:** search, ranking, ambiguity handling, explicit source override, explainable recommendations and diagnostics.
6. **Add optional ecosystems selectively:** only when a concrete user need is not met by the initial sources.

Each step needs a focused PR, tests and a status update. Do not start with a giant all-sources integration.

## 9. Non-goals and safeguards

- XPM is not a reason to replace Flathub or rewrite Nix/Flatpak.
- Do not download every package from every repository into one giant local database. Use source indexes/metadata and query the relevant backends.
- Do not treat a matching package name as proof that two results are the same application.
- Do not mark software Xlin Verified based only on upstream claims or community reports.
- Do not install gaming, developer, creator or business toolchains in the default Personal base.
- Do not make Xlin ID, a public profile or a user-type label a prerequisite for package installation.
