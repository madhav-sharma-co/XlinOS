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
| Areas | `system`, `hardware`, `user`, `service`, `process`, `security`, `diagnose`, `config` |
| Verbs | `show`, `list`, `status`, `check`; mutating verbs (`set`, `enable`, `add`) come only in later versions and need privilege |
| Output | human-readable by default; `--json` prints one JSON document to stdout, nothing else |
| Streams | results to stdout; messages, warnings and errors to stderr |
| Exit codes | `0` success; `1` runtime failure; `2` usage error; `3` permission denied; `4` not supported on this system |
| Colour | success green, normal text white (terminal default), information and commands blue, errors and critical warnings red. Disabled when `NO_COLOR` is set, when stdout is not a terminal, with `--color never`, or when `TERM=dumb`. Meaning must never depend on colour alone: errors carry the word "error", success the word "ok" |
| Help | `xlin help`, `xlin <area> --help`; every command has an example |
| Idempotence | read commands have no side effects; mutating commands must be idempotent or say why not |
| Honesty | a command that cannot read a value says "unavailable" and why; it never prints a made-up value |
| Stability | JSON field names are a public interface once 1.0.0 ships; additions are allowed, removals need a major version |

Global options: `--json`, `--color <auto|always|never>`, `--help`, `--version`, `--quiet`.

## 3. Running `xlin` with no arguments

**Eventual** behaviour (target 1.0.0): print the complete, beginner-friendly XlinOS manual: what XlinOS is, how the prompt and privilege levels work, the command areas with one example each, where to get help, how to use `xpm` for packages. It is paged when stdout is a terminal.

**0.1 behaviour:** print a short overview with the version, the list of available areas and a pointer to `xlin help`. The README states plainly that the full manual is not yet written. This is deliberate: a half-written manual would be a false claim.

## 4. Initial 0.1 scope

Read-only commands over real data sources, each with human and JSON output and tests.

| Command | Data source | Notes |
|---|---|---|
| `xlin --version`, `xlin version` | build metadata | includes `xlin-core` version |
| `xlin system show` | `/usr/lib/os-release` (fall back `/etc/os-release`), `uname`, `/proc/uptime`, hostname | shows OS name and version, kernel release, uptime |
| `xlin system kernel` | `uname`, `/proc/cmdline`, `/proc/version` | reports whether the release ends in `-xlin`; does not claim anything else about the kernel |
| `xlin hardware show` | `/proc/cpuinfo`, `/proc/meminfo`, `/sys/class/dmi/id/*`, block devices from `/sys/block` | CPU model, memory, vendor and product name, disks |
| `xlin security status` | `/sys/kernel/security/lsm`, `/sys/module/apparmor/parameters/enabled`, lockdown file, `/proc/sys/kernel/*` hardening values | read-only report of active LSMs and kernel hardening state; marks missing files as "unavailable" |
| `xlin service status [NAME]` | systemd (`systemctl show`) | read-only; fails with exit 4 if systemd is not PID 1 |
| `xlin user list` | `/etc/passwd`, `/etc/group` | human accounts (UID >= 1000) and group membership; never reads `/etc/shadow` |
| `xlin diagnose` | the above, plus `systemctl --failed`, disk free space, kernel taint flag | prints a checklist; each line `ok`, `warning` or `error` with the evidence |

Explicitly **not** in 0.1: any mutating command, SUS or SUR elevation, `xlin config`, process control, networking changes, anything about packages, the full manual, shell completions, localisation.

## 5. Output examples (target format)

```text
$ xlin system show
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

$ xlin diagnose
ok       kernel is an Xlin kernel (6.18.64-xlin)
ok       no failed systemd units
warning  lockdown mode is "none" (development configuration)
error    /sys/kernel/security is not mounted: cannot read LSM list
```

(Examples show the intended shape. The values are illustrative and were not produced by a program.)

## 6. Prompt

The prompt is a shell prompt, not part of the `xlin` binary. It is shipped as a shell snippet (`/etc/profile.d/`, bash first) generated by XlinOS, so that it works in any terminal.

| Privilege | Symbol | Example |
|---|---|---|
| Normal user | `❯` | `user@xlin ~/docs ❯` |
| SUS administrator | `◆` | `admin@xlin ~/docs ◆` |
| SUR root | `!` | `root@xlin ~/docs !` |

Rules: user name from the effective user; host name is the system host name (default `xlin`); the directory is `$PWD` with `$HOME` replaced by `~`; the symbol is chosen from the effective identity, never from a variable the user can set; colour only when the terminal supports it, otherwise the same text with no escape codes; non-UTF-8 terminals fall back to `>`, `*` and `#`. How SUS is detected is **Unresolved** (see [SECURITY-ARCHITECTURE.md](SECURITY-ARCHITECTURE.md)).

## 7. Testing requirements

- Unit tests in `xlin-core` against fixture files (a fake `/proc`, `/sys` and `os-release` tree passed in by path, so tests are hermetic).
- Golden tests for human output and JSON schema, with colour on and off.
- Integration test: run the real binary in CI on the Ubuntu runner (generic Linux) and inside the Arch live ISO self-test.
- `cargo fmt --check`, `cargo clippy -- -D warnings`, `cargo test`, `cargo deny` or equivalent licence check.
- No test may pass by mocking the operating system call that the command exists to perform, except where a fixture directory is explicit in the test name.

## 8. Unresolved

- Command naming of areas (singular vs plural) is a proposal; confirm before 0.1 is tagged.
- Whether `xlin config` reads `/etc/xlin/` (layout undecided, MASTER-ARCHITECTURE U4).
- Manual format and language support for the no-argument manual.
