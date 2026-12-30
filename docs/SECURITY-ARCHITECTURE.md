<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS security architecture

Status: **Stage 3 implemented in the live-ISO test image** (decisions S1 to S4 and S8 are settled; see section 4a). The implementation has been run on a Linux sandbox and is tested in a QEMU boot in CI; it has **not** been tested on physical hardware, and nothing here is a claim that XlinOS is secure. Section 8 states what is true today and [THREAT-MODEL.md](THREAT-MODEL.md) lists the residual risks.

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

## 4. Implementation requirements (S1 to S4 and S8 settled, see section 4a)

| # | Requirement | Question |
|---|---|---|
| S1 | Separate credential for SUS and SUR | PAM modules and storage: separate shadow-style file, `pam_userdb`, hardware token, or the account password plus a second factor? |
| S2 | How `xlin` detects SUS for the prompt | group membership only, or an active authenticated session with timeout? |
| S3 | Session lifetime and timeout | how long an elevation lasts; re-authentication rules |
| S4 | Brute-force protection | `pam_faillock` thresholds per level |
| S5 | Auditing | journal fields, retention, tamper resistance (forward-secure sealing) |
| S6 | Recovery when the SUR credential is lost | **Decided 2026-12-23: printed recovery key (option A).** Built in the installed base (`xlin-recover`, boot entry "XlinOS recovery"); tested in a VM only, see INSTALLER-DESIGN.md. Email recovery was considered and left out. |
| S7 | Interaction with display managers and XDE | graphical prompts (polkit agent) |
| S8 | What SUS may and may not do | the capability list; no package management bypass |
| S9 | First-boot account creation | who creates SUS and SUR, and how the first credentials are set securely |
| S10 | Release signing key and update authenticity | offline key (kernel repo `docs/RELEASE-SIGNING.md`), XPM repository keys |
| S11 | Secure Boot | deferred; kernel docs: not supported yet |

## 4a. Decisions taken in Stage 3 and what was built

Decided by the project owner (Madhav Sharma) before implementation:

| # | Decision |
|---|---|
| S1 | Separate credential per level, each with its own PAM service (`xlin-sus`, `xlin-sur`) using `pam_unix`. |
| S2, S3 | Active-session model. A successful login creates a session that lasts 15 minutes; the `◆` and `!` prompt symbols show only while a verified session is live. |
| S4 | `pam_faillock`: SUS locks after 5 failures, SUR after 3; lockout 10 minutes; every failure is logged to the journal. |
| S8 | SUS starter list: start, stop and restart services; read all logs; create and lock users; set the host name. Everything else needs SUR. SUS is not root. Packages are not managed by `xlin` (that is `xpm` only); `xpm` install, remove, update and upgrade need SUS. |

Decided while implementing (documented here so they can be reviewed):

- Only members of the system group `xlin-admin` may log in to SUS or SUR.
- The SUS credential is the password of a locked-down credential account `sus-NAME` (one per administrator); the SUR credential is the password of the account `sur`. These accounts are never used for login shells.
- `user delete`, `system reboot` and `system shutdown` need SUR.
- **Protected accounts (maintainer decision, 2026-12-17):** the `sur` account can never be created, locked, changed or deleted through any `xlin` operation; `sus-NAME` credential accounts cannot be touched directly and are removed together with their administrator; the last administrator (regular member of `xlin-admin`) cannot be deleted, so a machine never returns to "only `sur`". The helper enforces this itself (`xlin-privd`, `ops.rs`, unit-tested) and the base boot test checks it.
- `xlin` itself is never setuid. A socket-activated root helper, `xlin-privd` (`/run/xlin/privd.sock`, one process per connection, systemd `Accept=yes`), identifies the caller with `SO_PEERCRED`, checks PAM, and on success writes a root-owned session file `/run/xlin/sessions/UID.LEVEL` holding an expiry time. Operations run only when a live session exists for the caller (a SUR session also satisfies SUS operations; SUS cannot do SUR operations).
- The prompt (`xlin prompt`) trusts only root-owned, non-group/world-writable regular session files, and reads the real UID from `/proc/self/status`. Environment variables and files owned by the user cannot change it.
- Operations execute fixed programs by absolute path (`systemctl`, `journalctl`, `useradd`, `usermod`, `userdel`, `hostnamectl`), with a cleared environment, arguments after `--`, no shell, validated names, and accounts with UID below 1000 refused for lock and delete.
- **Editing system files (`xlin file`, SUR only).** The editor never runs as root: it works on a private copy as the user, and only the new text is sent to the helper. The helper re-checks the SUR session and the name, refuses links and any directory that others than root can change, replaces the file in one step keeping owner and permissions (not ACLs or extended attributes), keeps the previous version in a root-only directory, and logs the file name, never the content. The account files and the SUS and SUR PAM files are refused so that the rules for `sur` and the last administrator are not broken by accident; this is not a barrier against SUR, which is root.
- Passwords are read from a terminal with echo off or from standard input (`--password-stdin`), never from arguments; they are sent over the local socket only, wiped from memory after use on a best-effort basis, and never logged.
- Only the helper crate `xlin-privd` contains `unsafe` code (PAM and `SO_PEERCRED` calls, in `ffi.rs`); `xlin-core` and `xlin-cli` still forbid it.

Still open: S5 (audit retention and sealing beyond the journal lines now written), S6 (recovery key: built for the installer path, not for hardware; GRUB editing is not password-protected, so someone with the machine can still boot with `init=` on the kernel line, which the key does not change), S7 (graphical prompts), S9 for the installer part (in the source-built base the first-boot setup creates `sur` and the first administrator on the console, see base/README.md, X4c; the installer is not built), S10, S11.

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
- The live image still autologins as root with no password, so it is not a secure system. SUS/SUR exist for ordinary accounts, but nothing provisions real `sur` or `sus-NAME` credentials on a user's machine yet (S9). No firewall.
- AppArmor is enabled in the image (service `apparmor.service`); no XlinOS-specific profiles exist.
- No signature verification of the kernel package beyond hashes (no release key exists).

## 9. Acceptance criteria for the security milestone (first implementation, not Stage 0)

1. A design review approves S1 to S4 and S8. (Approved by the project owner; see section 4a.)
2. A VM test proves: a normal user cannot run a SUS operation without the SUS credential; SUS cannot do SUR operations; wrong credentials fail with exit 3 and a journal entry.
3. A test proves the prompt symbol changes only with real identity (cannot be spoofed by `export`).
4. No password, hash or token appears in any log or in the process arguments (tested).
5. A threat model document exists and lists residual risks: [THREAT-MODEL.md](THREAT-MODEL.md).
