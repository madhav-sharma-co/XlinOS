<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS security architecture

Status: **Proposed.** The SUS/SUR model below is a design, not an implementation. Nothing here is a claim that XlinOS is secure; see section 8 for what is true today.

## 1. Principles

1. Use established Linux mechanisms (PAM, `sudo` or `polkit`, file permissions, systemd, AppArmor). Do not write a custom authentication or credential store.
2. Never store passwords in plain text, reversible form or in a custom format. Credentials live only where PAM keeps them (`/etc/shadow` hashes, or a PAM module's own store).
3. No fake privilege escalation: a prompt symbol, a variable or a wrapper that *looks* elevated while the process is not is forbidden. Elevation must change the real effective identity or capability set, and the kernel must enforce it.
4. Least privilege: `xlin` runs unprivileged. Only the specific operation that needs privilege is elevated, and only after the user authenticates.
5. Fail closed and say so: if authentication or authorisation is unavailable, the command refuses with exit code 3 and an explanatory error.
6. Everything privileged is logged through the journal with the real user, the command and the result.
7. No development credentials, empty root password or autologin in anything described as a release (see section 8: the live test image currently has them).

## 2. Privilege levels

| Level | Prompt | Meaning | Identity (proposed) |
|---|---|---|---|
| Normal user | `❯` | daily work, no system changes | ordinary account, UID >= 1000 |
| SUS administrator | `◆` | manage the system through audited, limited commands | an ordinary account that is a member of an administrator group and has its **own, separate credential** from the login password |
| SUR root | `!` | full control, rare, recovery and low-level work | UID 0 with its **own credential**, distinct from SUS |

SUS and SUR "use separate credentials" (requirement). SUS is not root: it holds a defined set of permissions, granted by policy. SUR is root.

## 3. Proposed mechanism (needs maintainer approval: U5)

```text
user ──`xlin ...` (unprivileged)──> xlin-core read operations
  │
  └── privileged operation ──> authorisation front-end ──> PAM stack ──> helper (small, audited)
                               (polkit or sudo policy)     (separate service
                                                            names: xlin-sus, xlin-sur)
```

- Two PAM service files (`/etc/pam.d/xlin-sus`, `/etc/pam.d/xlin-sur`) so each level can have its own credential source and policy (for example a different password file or hardware token), instead of one shared `su`/`sudo` configuration.
- SUS membership expressed as a **system group** (for example `xlin-admin`) and authorisation rules in polkit or `sudoers.d`. The group name and the choice between polkit and sudo are Unresolved.
- SUR is `root` obtained through a PAM service that requires the root credential; direct root login stays controlled by systemd/getty policy.
- A small privileged helper (setuid-free if possible: polkit `pkexec` style or systemd `run0`) executes only enumerated operations. `xlin` does not become setuid.
- The prompt symbol is derived from the real effective UID and group membership at prompt time, not from a user-controllable variable.

Alternative considered: a single `sudo` with `NOPASSWD` rules. Rejected: no separate credential, violates the requirement.

## 4. Unresolved implementation requirements

| # | Requirement | Question |
|---|---|---|
| S1 | Separate credential for SUS and SUR | PAM modules and storage: separate shadow-style file, `pam_userdb`, hardware token, or the account password plus a second factor? |
| S2 | How `xlin` detects SUS for the prompt | group membership only, or an active authenticated session with timeout? |
| S3 | Session lifetime and timeout | how long an elevation lasts; re-authentication rules |
| S4 | Brute-force protection | `pam_faillock` thresholds per level |
| S5 | Auditing | journal fields, retention, tamper resistance (forward-secure sealing) |
| S6 | Recovery when the SUR credential is lost | offline procedure without a backdoor |
| S7 | Interaction with display managers and XDE | graphical prompts (polkit agent) |
| S8 | What SUS may and may not do | the capability list; no package management bypass |
| S9 | First-boot account creation | who creates SUS and SUR, and how the first credentials are set securely |
| S10 | Release signing key and update authenticity | offline key (kernel repo `docs/RELEASE-SIGNING.md`), XPM repository keys |
| S11 | Secure Boot | deferred; kernel docs: not supported yet |

## 5. Trust boundaries

```text
firmware (UEFI)  ->  bootloader  ->  kernel + modules (signed)  ->  PID 1  ->  services
                                                                       |
                                  AppArmor profiles (kernel LSM) <-----+
user programs  <- ordinary account
SUS tools      <- authenticated, audited, policy-limited
SUR            <- root credential
```

- The kernel boundary: Xlin v1.0.0 enables AppArmor, Yama, Landlock, signed modules, KASLR; lockdown is present in mode `none`; Secure Boot is unsupported (kernel release notes).
- XlinOS must write and test AppArmor profiles for its own services; none exist yet.
- Package trust: XPM verifies signatures; see [PACKAGE-MANAGEMENT.md](PACKAGE-MANAGEMENT.md).

## 6. Supply chain

- Kernel: consumed as a pinned release artifact, verified by SHA-256 and expected source commit (`scripts/verify-kernel-package.sh`). Signature verification is added when the maintainer creates the release key.
- Source-built base (future): every source tarball pinned by URL and SHA-256; build scripts run in CI; SBOM per release.
- Firmware blobs: pinned, hashed, licences recorded.
- Never disable signature or checksum verification to make a build pass (existing CONTRIBUTING rule).

## 7. Vulnerability handling

Kernel updates follow the Xlin repository's `docs/SECURITY-UPDATES.md` (a *proposed* process, not yet operated). XlinOS needs its own security-contact and advisory process before any public image: **Unresolved**, create `SECURITY.md` in a later stage.

## 8. Known gaps in the code that exists today

Verified by reading the repository at `2ecf514`:

- The live ISO autologins as root on tty1 and the serial console, and runs `passwd -d root` (no root password). `docs/LIVE-ISO.md` already says so. It is a hardware-test image and must never be presented as a secure system.
- No user accounts, no SUS/SUR, no PAM configuration beyond Arch defaults, no firewall.
- AppArmor is enabled in the image (service `apparmor.service`); no XlinOS-specific profiles exist.
- No signature verification of the kernel package beyond hashes (no release key exists).

## 9. Acceptance criteria for the security milestone (first implementation, not Stage 0)

1. A design review approves S1 to S4 and S8.
2. A VM test proves: a normal user cannot run a SUS operation without the SUS credential; SUS cannot do SUR operations; wrong credentials fail with exit 3 and a journal entry.
3. A test proves the prompt symbol changes only with real identity (cannot be spoofed by `export`).
4. No password, hash or token appears in any log or in the process arguments (tested).
5. A threat model document exists and lists residual risks.
