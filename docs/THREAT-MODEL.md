<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# XlinOS threat model: SUS and SUR (Stage 3)

Scope: the privilege mechanism in [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) section 4a (`xlin`, `xlin-privd`, the PAM services, session files). Out of scope: the kernel, the package manager, the desktop, physical attacks.

## Assets

The SUS and SUR credentials; the right to run privileged operations; the integrity of the prompt as an indicator; the audit trail in the journal.

## Attackers considered

1. An unprivileged local user or process without credentials.
2. An administrator (in `xlin-admin`) trying to exceed SUS.
3. A process running as a user whose session is live.
4. A reader of logs and process lists.

## Threats and mitigations

| Threat | Mitigation | Test |
|---|---|---|
| Run a privileged operation without a session | Helper requires a live root-owned session file for the caller's UID (from `SO_PEERCRED`, not from the request) | VM and local: exit 3 |
| Guess a password | `pam_faillock` 5 tries (SUS) and 3 (SUR), 10 minute lockout, 1 second delay per failure, journal line per failure | VM: lockout after 5 and 3 failures |
| Non-admin logs in | Group check `xlin-admin` before PAM | VM: `reason=not-in-xlin-admin` |
| Reuse the SUS password for SUR | Separate PAM service and credential account | VM |
| SUS does SUR work | Operation table gives each op a required level; SUS cannot satisfy SUR | VM |
| Spoof the prompt with `export`, `PS1`, or a forged file | Prompt reads real UID and trusts only root-owned, non-writable regular files, not symlinks; expiry checked | VM and CLI tests |
| Password on the command line | `--password` is rejected as an unknown option (exit 2); password read from tty or stdin | VM and CLI tests |
| Password in logs | Never logged; journal searched for it | VM |
| Command or argument injection in operations | Names validated; fixed absolute program paths; cleared environment; args after `--`; no shell | unit tests |
| Damage to system accounts | UID below 1000 refused for lock and delete | VM |
| Oversize or malformed requests | 1024 byte limit, strict parser | unit and local tests |
| Helper hang | `RuntimeMaxSec=120`, `MaxConnections=16`, `NoNewPrivileges`, `PrivateTmp`, `RestrictAddressFamilies=AF_UNIX` | review only |

## Residual risks (not fixed)

- **Same-user processes share the session.** Any process running as the user can use that user's live session, like a `sudo` timestamp. Logging out or the 15 minute expiry limits the window.
- **Lockout denial of service.** The `sur` credential is shared, so someone able to submit three wrong SUR passwords (a member of `xlin-admin`) can lock SUR for everyone for 10 minutes. Likewise for a given `sus-NAME`.
- **The helper runs as root** and contains `unsafe` FFI to PAM; a bug there is a root bug. It is small, has no external crates and is the only crate with `unsafe`, but it has had no independent audit or fuzzing.
- **Passwords exist in process memory** briefly; wiping is best effort.
- **The live image has a passwordless root autologin**; SUS/SUR do not protect that image. Real credential provisioning (S9) and recovery (S6) are not implemented.
- **Audit** is the journal only: no remote copy, no sealing (S5).
- **PAM and `pam_faillock` come from Arch**; their behaviour is taken from upstream, not re-reviewed here.
- **Testing limits:** exercised on a Linux sandbox and in a QEMU boot in CI; not on physical hardware; no penetration test.
