<!--
SPDX-FileCopyrightText: 2026 Axion Co.
SPDX-License-Identifier: CC-BY-4.0
-->

# Xlin CLI specification

Status: **Proposed. No CLI code exists.** Nothing here may be described as implemented until it has a test.

## 1. Purpose and boundary

`xlin` manages **XlinOS system functionality only**: system information and settings, hardware information, users and permissions, services and processes, security status, diagnostics, configuration.

`xlin` does **not** install, remove, search, update or query repositories of packages. That is `xpm` ([PACKAGE-MANAGEMENT.md](PACKAGE-MANAGEMENT.md)). `xlin pkg ...` must not exist. `xlin` must print a pointer to `xpm` if a user tries a package verb.

Implementation: Rust, executable `xlin`, library `xlin-core`, workspace under `crates/` (see [MASTER-ARCHITECTURE.md](MASTER-ARCHITECTURE.md) section 6).

## 2. Command conventions

```text
xlin [GLOBAL OPTIONS] <area> <verb> [ARGS]
```

| Rule | Detail |
|---|---|
| Areas and top-level commands | areas `system`, `hardware`, `user`, `service`, `process`, `security`; top-level `doctor` and `help`; `config` is a later area |
| Verbs | `info`, `list`, `status`; mutating verbs (`set`, `enable`, `add`) come only in later versions and need privilege |
| Output | human-readable by default; `--json` prints one JSON document to stdout, nothing else |
| Streams | results to stdout; messages, warnings and errors to stderr |
| Exit codes | `0` success; `1` runtime failure; `2` usage error; `3` permission denied; `4` not supported on this system |
| Colour | success green, normal text white (terminal default), information and commands blue, errors and critical warnings red. Disabled when `NO_COLOR` is set, when stdout is not a terminal, with `--color never`, or when `TERM=dumb`. Meaning must never depend on colour alone: errors carry the word "error", success the word "ok" |
| Help | `xlin help`, `xlin <area> --help`; every command has an example |
| Idempotence | read commands have no side effects; mutating commands must be idempotent or say why not |
| Honesty | a command that cannot read a value says "unavailable" and why; it never prints a made-up value |
| Stability | JSON field names are a public interface once 1.0.0 ships; additions are allowed, removals need a major version |

Global options: `--json`, `--color <auto|always|never>`, `--help`, `--version`, `--quiet` (affects `doctor` only: hides `ok` lines), `--root DIR` (read the system files from a mounted or fixture tree instead of `/`; used by tests and for inspecting a mounted image; `service list` is not available with it). `xlin help [TOPIC]` shows help; `xlin help manual` shows the manual. `xlin user info [NAME]` describes the current or a named user.

**Exit codes (implemented):** 0 success; 1 runtime failure (for `doctor`: at least one check is `error`; warnings alone exit 0); 2 usage error, including package verbs; 3 permission denied; 4 unsupported (for example systemd is not running). Values that cannot be read are reported as unavailable with the reason, never invented; in JSON they are `null` plus an `unavailable` object. Every JSON document has `"schema": 1` and a `"command"` field. `xlin help` and `xlin --version` are kept as the standard entry points (`xlin version` is not a separate command).

## 3. Running `xlin` with no arguments: the XlinOS manual

**Requirement (confirmed by the maintainer):** running `xlin` with no arguments displays the complete, beginner-friendly XlinOS command manual. This is part of the first CLI milestone (Stage 1), not a feature deferred to XlinOS 1.0.0.

Behaviour:

- Exit code 0. On a terminal the manual is shown through the user's pager (`$PAGER`, falling back to `less`, falling back to plain output); when stdout is not a terminal it is printed as plain text with no colour codes. Lines are wrapped for an 80-column terminal.
- The manual is embedded in the binary (built from a text source kept next to the crate), so it works offline, in a recovery shell and on the first boot.
- `xlin help` shows the short command summary; `xlin help manual` (and plain `xlin`) shows the manual; `xlin <area> --help` shows the help for one area.

Required content, in this order:

| # | Section | What it must contain |
|---|---|---|
| 1 | Welcome | What XlinOS is, what `xlin` does and does not do, the difference between `xlin` (system) and `xpm` (packages) |
| 2 | Prompt and privilege levels | The three prompts (`❯` normal user, `◆` SUS administrator, `!` SUR root), what each level may do, how to tell which one you are in, and a plain statement of which levels are available in this version |
| 3 | First steps | Moving around, creating, copying, moving, deleting and viewing files and editing text with the standard tools (`ls`, `cd`, `mkdir`, `cp`, `mv`, `rm`, `less`, `nano`), and how to read their built-in help. The manual explains them; it does not re-implement them |
| 4 | Command reference | Every `xlin` command, with a plain-language explanation, at least one example with typical output, how to read the output and the `--json` form |
| 5 | Packages | That packages are managed only by `xpm`, with its main commands (install, remove, search, info, update, upgrade, repositories) and a statement of whether `xpm` is available in this version |
| 6 | Troubleshooting | At least: no network, a failed service, a full disk, "permission denied", a program that will not start, an unexpected prompt symbol, how to read `xlin doctor` output, how to collect a report for a bug |
| 7 | Getting help | Where documentation, the issue tracker and the source live |

Rules:

- **Honesty:** the manual describes only what exists in that build. A feature that is not available says so ("not available in this version"), and the manual never shows invented output. Example output is taken from a real run.
- **Consistency test:** a test fails if a command listed by `xlin help` is missing from the manual, or the manual documents a command that does not exist.
- **Beginner-friendly:** short sentences, no unexplained jargon, every command shows an example. A reviewer who has not used Linux must be able to follow section 3 (reviewed by hand; not automatable).
- **Single source:** the manual text and the command help are not duplicated by hand where they can be generated from the same definitions.

## 4. Initial 0.1 scope (first CLI milestone)

Preferred commands (maintainer-confirmed names), all read-only, over real data sources, each with human and JSON output and tests:

| Command | Data source | Notes |
|---|---|---|
| `xlin` | embedded manual | the full manual, section 3 |
| `xlin help [TOPIC]` | embedded help | short summary; topics are areas and `manual` |
| `xlin --version` | build metadata | includes `xlin-core` version |
| `xlin system info` | `/usr/lib/os-release` (fall back `/etc/os-release`), `uname`, `/proc/uptime`, `/proc/cmdline`, hostname | OS name and version, kernel release (and whether it ends in `-xlin`), architecture, hostname, uptime; does not claim anything else about the kernel |
| `xlin hardware info` | `/proc/cpuinfo`, `/proc/meminfo`, `/sys/class/dmi/id/*`, block devices from `/sys/block` | CPU model, memory, vendor and product name, disks |
| `xlin user info [NAME]` | `/etc/passwd`, `/etc/group`, current effective identity | the current user (name, UID, groups, home, shell, privilege level) and, with a name, that account; never reads `/etc/shadow` |
| `xlin service list [--failed]` | systemd (`systemctl list-units`, `systemctl show`) | read-only; exit 4 if systemd is not PID 1 |
| `xlin process list` | `/proc` | PID, user, state, memory and command of running processes; read-only |
| `xlin security status` | `/sys/kernel/security/lsm`, `/sys/module/apparmor/parameters/enabled`, lockdown file, `/proc/sys/kernel/*` hardening values | active LSMs and kernel hardening state; missing files reported as "unavailable" |
| `xlin doctor` | the above, plus failed units, disk free space, kernel taint flag | prints a checklist; each line `ok`, `warning` or `error` with the evidence |

Explicitly **not** in 0.1 (the mutating and elevation commands arrived in Stage 3, see section 9): any mutating command, SUS or SUR elevation, `xlin config`, killing or signalling processes, starting or stopping services, networking changes, shell completions, localisation, and anything about packages.

### Out of scope for `xlin` permanently

- **Package commands.** `xlin install`, `xlin remove`, `xlin search`, `xlin update`, `xlin upgrade`, `xlin pkg` and any repository commands do not exist. Typing one exits with code 2 and prints: "Packages are managed by xpm. Try: xpm --help".
- **Standard shell and file commands.** `xlin` does not implement `ls`, `cp`, `mv`, `rm`, `cat`, `ps`, `ip`, text editing and the like. XlinOS ships mature upstream tools for those (see [ROADMAP.md](ROADMAP.md), "XlinOS v1.0.0 product acceptance criteria"). `xlin` reads system state and presents it; where an upstream tool already does the job (for example `ip` for networking), the manual points to it instead.

## 5. Output examples (target format)

```text
$ xlin system info
XlinOS            1.0.0 (live test image)
Kernel            6.18.64-xlin
Architecture      x86_64
Hostname          xlin
Uptime            2 h 14 min

$ xlin security status --json
{
  "schema": 1,
  "lsm": ["landlock", "lockdown", "yama", "apparmor", "bpf"],
  "apparmor": { "enabled": true },
  "lockdown": { "mode": "none" }
}

$ xlin doctor
ok       kernel is an Xlin kernel (6.18.64-xlin)
ok       no failed systemd units
warning  lockdown mode is "none" (development configuration)
error    /sys/kernel/security is not mounted: cannot read LSM list
```

(Examples show the intended shape. The values are illustrative and were not produced by a program. Once the CLI exists, the manual's examples are replaced by real output.)

## 6. Prompt

The prompt is a shell prompt, not part of the `xlin` binary. It is shipped as a shell snippet (`/etc/profile.d/`, bash first) generated by XlinOS, so that it works in any terminal.

| Privilege | Symbol | Example |
|---|---|---|
| Normal user | `❯` | `user@xlin ~/docs ❯` |
| SUS administrator | `◆` | `admin@xlin ~/docs ◆` |
| SUR root | `!` | `root@xlin ~/docs !` |

Rules: user name from the effective user; host name is the system host name (default `xlin`); the directory is `$PWD` with `$HOME` replaced by `~`; the symbol is chosen from the effective identity, never from a variable the user can set; colour only when the terminal supports it, otherwise the same text with no escape codes; non-UTF-8 terminals, `TERM=dumb` and the Linux text console (`TERM=linux`, whose font has no `❯`) fall back to `>`, `+` and `!`. The symbol comes from `xlin prompt`, which shows `◆` or `!` only while a verified session exists (see section 9 and [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md) section 4a). Snippet: `PS1='\u@\h \w $(xlin prompt) '`.

## 7. Testing requirements

- Unit tests in `xlin-core` against fixture files (a fake `/proc`, `/sys` and `os-release` tree passed in by path, so tests are hermetic).
- Golden tests for human output and JSON schema, with colour on and off.
- Integration test: run the real binary in CI on the Ubuntu runner (generic Linux) and inside the Arch live ISO self-test.
- `cargo fmt --check`, `cargo clippy -- -D warnings`, `cargo test`, `cargo deny` or equivalent licence check.
- Manual tests: `xlin` with no arguments exits 0 and prints every section of section 3; the command list in the manual and in `xlin help` are identical; output to a pipe contains no escape codes; package verbs exit 2 with the `xpm` pointer.
- No test may pass by mocking the operating system call that the command exists to perform, except where a fixture directory is explicit in the test name.

## 8. Unresolved

- Whether kernel-level detail beyond `xlin system info` needs its own area later (for example `xlin kernel info`).
- Whether `xlin config` reads `/etc/xlin/` (layout undecided, MASTER-ARCHITECTURE U4).
- Manual source format (plain text versus a Markdown subset rendered at build time) and the translation plan (English first; the earlier XlinOS installer work shipped five languages).
- (Resolved in Stage 3) `xlin user info` reports the privilege level and the SUS and SUR session states from verified session files.

## 9. Privileged commands (Stage 3)

| Command | Needs | Notes |
|---|---|---|
| `xlin prompt` | nothing | prints `❯`, `◆` or `!` (ASCII `>`, `+`, `!` when `TERM` is `dumb` or `linux`, or the locale is not UTF-8); JSON `{level, symbol}` |
| `xlin sus login`, `xlin sur login` | membership of `xlin-admin` and the level's password | password prompt with echo off, or `--password-stdin`; a password is never accepted as an argument |
| `xlin sus logout`, `xlin sur logout` | an active session | ends the session |
| `xlin sus status`, `xlin sur status` | nothing | JSON `{active, seconds_left}` |
| `xlin service start|stop|restart NAME` | SUS | |
| `xlin log show [SERVICE]` | SUS | reads all logs |
| `xlin user create NAME`, `xlin user lock NAME` | SUS | system accounts refused for lock |
| `xlin hostname set NAME` | SUS | |
| `xlin user delete NAME`, `xlin system reboot`, `xlin system shutdown` | SUR | `user delete` refuses `sur`, `sus-*` credential accounts, system accounts and the last administrator; deleting an administrator also removes its `sus-NAME` credential account |
| `xlin file edit FILE` | SUR | runs `$VISUAL`, `$EDITOR`, else `nano`, else `vi` **as the user** on a private copy, then saves through the helper |
| `xlin file replace FILE SOURCE` | SUR | saves the content of `SOURCE` as `FILE` |

`xlin file` handles text files up to 256 KiB under `/etc`, `/boot` and `/usr/local`, given by a plain name (no `..`, spaces or links). It refuses the account files (`passwd`, `shadow`, `group`, `gshadow`, `subuid`, `subgid` and their backups) and the `xlin-sus` and `xlin-sur` PAM files. A file that changed while being edited is not overwritten. The previous version is kept in `/var/lib/xlin/backups` (root only), one per file.

Exit codes: 0 done, 1 failed, 2 usage, 3 not allowed (no session, wrong password, not in `xlin-admin`, locked out), 4 the helper is not running or `--root` was used. `xlin user info --json` now carries `privilege: {level: user|sus|sur|root, sus: active|inactive, sur: active|inactive}`. None of these commands touch packages.
