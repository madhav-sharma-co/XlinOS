<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS product direction and priorities

Status: **Product direction agreed by the maintainer; implementation is not implied.** This document records the intended direction so contributors and coding assistants can follow it without treating future ideas as current requirements.

## 1. The governing principle

> **Make it work completely first. Make it beautiful afterwards.**

XlinOS must become a genuinely usable, reliable operating system before the project spends significant effort on visual polish, animations, branding flourishes or optional ecosystem features.

This does not mean that usability, accessibility or coherent design are unimportant. It means that visual refinement must not hide missing functionality or delay core engineering.

## 2. Priority order

1. **Working operating-system foundation**
   - Reproducible builds and a traceable Xlin kernel integration.
   - Reliable UEFI boot, root filesystem, init, login, users, permissions and shutdown.
   - Essential command-line tools, storage, networking, diagnostics and security.
   - Clear recovery and failure-handling paths.
2. **Working package and system-management workflows**
   - Complete XPM integration, including secure package/repository verification.
   - Integrate XPM with the XlinOS privilege model (sur/SUS/SUR) safely.
   - Provide a real XlinOS package repository, signing process and tested install/remove/update flows.
   - Make system updates and package transactions understandable and recoverable.
3. **Installable and maintainable system**
   - A reliable installer, installation validation and recovery.
   - Hardware support validated on real devices, not only virtual machines.
   - Documented supported configurations, limitations and upgrade path.
4. **Functional desktop and everyday usability**
   - Bring up XDE as a usable desktop after the core system is dependable.
   - Integrate display, input, audio, networking, power management, settings and essential applications.
   - Test the desktop on actual supported hardware.
5. **Visual refinement and ecosystem expansion**
   - Refine XDE's visual language, motion, details and polish.
   - Add optional feature packs, Store experiences and broader ecosystem services.
   - Pursue future identity/community services only when the core OS is stable.

The detailed release gates remain in [ROADMAP.md](ROADMAP.md) and [BUILD-AND-TESTING.md](BUILD-AND-TESTING.md). This document sets product priorities; it does not mark any milestone complete or replace its test criteria.

## 3. Installation experience: three setup paths

The planned installer offers three top-level setup paths:

### Personal
Install the default XlinOS system and its essential components. Do not automatically add specialist professional or business software.

### Professional
Ask the user which areas describe the work they want the computer prepared for. The planned categories are:
- Creator
- Gamer
- Developer
- Advanced
- Others

Allow more than one category.

### Business
Ask the user to type their business role (for example CEO, manager, worker, accountant, sales or a custom role). Do not force a fixed role list. Use the answer to produce software recommendations; do not assume every person with the same title has the same needs.

## 4. Setup Assistant recommendations are not identity

The installation questionnaire is a temporary recommendation flow, not a permanent operating-system user type.

1. The user chooses Personal, Professional or Business.
2. XlinOS asks the relevant follow-up question(s).
3. XlinOS detects the machine's relevant capabilities and constraints.
4. XlinOS presents a recommended package/configuration list.
5. Every optional recommendation can be unchecked; the user can continue with the selected items.
6. The installer shows a final summary, source, trust information, disk-space impact and any required reboot before applying changes.

The selected category or role must **not** be written as a permanent user classification, account attribute or public identity. Do not make later package access depend on the installation answers. Once installed, users can add or remove any software with XPM, regardless of the path they selected.

The installed packages and configuration naturally remain on the machine. The questionnaire answers themselves should not be retained as a profile unless a future, separately specified feature explicitly asks for consent.

Recommendations must be hardware-aware and transparent. For example, a gaming recommendation should check graphics/Vulkan requirements and explain limitations; selecting Gamer is not a guarantee that every game will run.

## 5. Future idea: optional Xlin ID and public profile

This is a **future product idea only**, not part of the current OS completion scope.

After installation, a user may eventually be offered the option to create an online Xlin ID and an optional public profile. Possible profile fields include:
- Display name, username and avatar.
- User-selected type tags, such as Gamer, Developer, Creator, Student or Business.
- Interests, skills and a short biography.
- Optional website and social links.

Users may choose multiple tags, edit them later, or publish no profile at all. The profile must not restrict software, features or access to XlinOS.

Keep these concepts separate:
- **Local XlinOS account:** the account used to sign in to the computer.
- **Xlin ID:** a future online account for Xlin services.
- **Public profile:** optional information the user explicitly chooses to publish.

Privacy requirements for any future implementation:
- No Xlin ID or public profile is required to install or use XlinOS or XPM.
- Public visibility is opt-in, with fields private by default.
- Never publish local usernames, email addresses, device identifiers, hardware inventory, location or other machine data automatically.
- Explain what is public before publishing and provide edit, export and account deletion processes.
- Do not build this service until the core OS and its security/update foundations are dependable.

## 6. Rules for contributors and coding assistants

Before making changes:
1. Read this document, [ROADMAP.md](ROADMAP.md), [MASTER-ARCHITECTURE.md](MASTER-ARCHITECTURE.md), the relevant component design and the actual source code.
2. Inspect the current default branch, relevant branches, open pull requests and CI evidence. Do not assume an old status paragraph is still current.
3. Separate implemented, locally tested, CI-tested, VM-tested and real-hardware-validated claims.
4. Work on a topic branch and open a focused pull request. Do not push directly to main, merge PRs, close other people's PRs or rewrite history.
5. Do not start future Xlin ID/public-profile work or visual-polish work while core OS acceptance criteria remain unmet, unless the maintainer explicitly reprioritizes it.
6. Prefer small working vertical slices with tests over broad scaffolding and unimplemented promises.
7. Update documentation when implementation or evidence changes. Never change a status to complete without the corresponding evidence.

## 7. Definition of progress

A feature is not complete because its UI exists or its code compiles. Record:
- What works and what does not.
- Exact test command and environment.
- CI workflow/run or VM log where applicable.
- Hardware model and test result for hardware claims.
- Security and recovery implications.
- Known limitations and next acceptance criterion.

The project's near-term success is a dependable, installable, maintainable XlinOS—not the number of features listed on a roadmap.
