// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The privileged operations. Each one runs a fixed program with arguments that were checked by
//! `xlin_core::privilege::Op::parse`. There is no shell, the environment is cleared and the programs
//! are found only in the system directories listed here.

use std::path::PathBuf;
use std::process::{Command, Stdio};
use xlin_core::privilege::{Op, ADMIN_GROUP};
use xlin_core::user::{GroupEntry, PasswdEntry};
use xlin_core::{user, Root};

/// Where the system tools live. `/usr/bin` on XlinOS; `/usr/sbin` also exists on some other systems.
const TOOL_DIRS: [&str; 2] = ["/usr/bin", "/usr/sbin"];
/// Accounts below this number are system accounts. SUS and SUR operations on people refuse them.
const FIRST_REGULAR_UID: u32 = 1000;
/// Lines shown by `xlin log show`.
const LOG_LINES: &str = "200";

/// One program invocation: the tool name and its arguments.
#[derive(Debug, PartialEq, Eq)]
pub struct Plan {
    pub tool: &'static str,
    pub args: Vec<String>,
}

fn unit(name: &str) -> String {
    if name.ends_with(".service") {
        name.to_string()
    } else {
        format!("{name}.service")
    }
}

/// The package manager runs in its own transient service: the helper's service has no network, and its
/// time limit must not cut an installation in half.
fn package_plan(action: &[&str], names: Option<&str>) -> Plan {
    let mut args: Vec<String> = [
        "--quiet",
        "--wait",
        "--pipe",
        "--collect",
        "--setenv=LC_ALL=C.UTF-8",
        "--",
        "/usr/lib/xpm/xpm",
        "--noconfirm",
        "--color",
        "never",
    ]
    .iter()
    .chain(action)
    .map(|s| (*s).to_string())
    .collect();
    if let Some(names) = names {
        args.push("--".to_string());
        args.extend(names.split(',').map(str::to_string));
    }
    Plan {
        tool: "systemd-run",
        args,
    }
}

/// The operations whose output is sent while they run.
pub fn is_streaming(op: &Op) -> bool {
    matches!(
        op,
        Op::PackageInstall(_) | Op::PackageRemove(_) | Op::PackageRefresh | Op::PackageUpgrade
    )
}

/// Runs a package operation with its output going straight to `output`, and returns the exit code.
pub fn run_streaming(op: &Op, output: std::os::fd::OwnedFd) -> Result<i32, String> {
    let plan = plan(op);
    let path = find_tool(plan.tool).ok_or_else(|| format!("{} is not installed", plan.tool))?;
    let errors = output
        .try_clone()
        .map_err(|e| format!("cannot pass on the output: {e}"))?;
    let status = Command::new(path)
        .args(&plan.args)
        .env_clear()
        .env("PATH", "/usr/bin")
        .stdin(Stdio::null())
        .stdout(Stdio::from(output))
        .stderr(Stdio::from(errors))
        .status()
        .map_err(|e| format!("cannot run {}: {e}", plan.tool))?;
    Ok(status.code().unwrap_or(1))
}

/// The program and arguments for an operation. Pure, so it can be tested without running anything.
pub fn plan(op: &Op) -> Plan {
    let owned = |items: &[&str]| items.iter().map(|s| (*s).to_string()).collect::<Vec<_>>();
    match op {
        Op::ServiceStart(name) => Plan {
            tool: "systemctl",
            args: [owned(&["start", "--"]), vec![unit(name)]].concat(),
        },
        Op::ServiceStop(name) => Plan {
            tool: "systemctl",
            args: [owned(&["stop", "--"]), vec![unit(name)]].concat(),
        },
        Op::ServiceRestart(name) => Plan {
            tool: "systemctl",
            args: [owned(&["restart", "--"]), vec![unit(name)]].concat(),
        },
        Op::LogShow(None) => Plan {
            tool: "journalctl",
            args: owned(&["--no-pager", "-n", LOG_LINES]),
        },
        Op::LogShow(Some(name)) => Plan {
            tool: "journalctl",
            args: [
                owned(&["--no-pager", "-n", LOG_LINES, "-u"]),
                vec![unit(name)],
            ]
            .concat(),
        },
        Op::UserCreate(name) => Plan {
            tool: "useradd",
            args: [owned(&["-m", "-s", "/bin/bash", "--"]), vec![name.clone()]].concat(),
        },
        Op::UserLock(name) => Plan {
            tool: "usermod",
            args: [owned(&["-L", "--"]), vec![name.clone()]].concat(),
        },
        Op::HostnameSet(name) => Plan {
            tool: "hostnamectl",
            args: [owned(&["set-hostname", "--"]), vec![name.clone()]].concat(),
        },
        Op::UserDelete(name) => Plan {
            tool: "userdel",
            args: [owned(&["-r", "--"]), vec![name.clone()]].concat(),
        },
        Op::SystemReboot => Plan {
            tool: "systemctl",
            args: owned(&["reboot"]),
        },
        Op::SystemShutdown => Plan {
            tool: "systemctl",
            args: owned(&["poweroff"]),
        },
        Op::PackageInstall(names) => package_plan(&["-S", "--needed"], Some(names)),
        Op::PackageRemove(names) => package_plan(&["-Rs"], Some(names)),
        Op::PackageRefresh => package_plan(&["-Sy"], None),
        Op::PackageUpgrade => package_plan(&["-Syu"], None),
        // No program: the helper reads and writes these itself (see `files`). `run` never gets here with them.
        Op::FileRead(_) | Op::FileWrite { .. } => Plan {
            tool: "",
            args: Vec::new(),
        },
    }
}

/// The credential accounts: `sur` (root credential) and `sus-NAME` (one per administrator). They are not people.
/// No operation may create, lock or delete them; `sur` in particular can never be deleted or changed.
pub fn is_credential_account(name: &str) -> bool {
    name == "sur" || name.starts_with("sus-")
}

/// Refuses an operation that names a credential account.
fn check_not_credential(name: &str) -> Result<(), String> {
    if name == "sur" {
        Err("the 'sur' account is protected: it can never be created, locked, changed or deleted here".to_string())
    } else if is_credential_account(name) {
        Err(format!(
            "'{name}' is an administrator credential account; it is removed together with its administrator"
        ))
    } else {
        Ok(())
    }
}

/// The regular accounts that are administrators: members of the admin group (listed, or by primary group).
fn admin_names(accounts: &[PasswdEntry], groups: &[GroupEntry]) -> Vec<String> {
    accounts
        .iter()
        .filter(|a| a.uid >= FIRST_REGULAR_UID)
        .filter(|a| {
            groups
                .iter()
                .any(|g| g.name == ADMIN_GROUP && (g.gid == a.gid || g.members.contains(&a.name)))
        })
        .map(|a| a.name.clone())
        .collect()
}

/// Refuses to delete the last administrator, so the machine is never left without one.
pub fn check_not_last_admin(
    name: &str,
    accounts: &[PasswdEntry],
    groups: &[GroupEntry],
) -> Result<(), String> {
    let admins = admin_names(accounts, groups);
    if admins.iter().any(|a| a == name) && admins.len() <= 1 {
        Err(format!(
            "'{name}' is the last administrator and cannot be deleted"
        ))
    } else {
        Ok(())
    }
}

/// Refuses an operation on a system account. The account must exist and be a regular one.
fn check_regular_account(name: &str) -> Result<(), String> {
    let accounts = user::passwd(&Root::host()).map_err(|e| e.to_string())?;
    match accounts.iter().find(|a| a.name == name) {
        None => Err(format!("there is no account '{name}'")),
        Some(a) if a.uid < FIRST_REGULAR_UID => Err(format!(
            "'{name}' is a system account; this operation is for regular accounts"
        )),
        Some(_) => Ok(()),
    }
}

fn find_tool(tool: &str) -> Option<PathBuf> {
    TOOL_DIRS
        .iter()
        .map(|dir| PathBuf::from(dir).join(tool))
        .find(|p| p.is_file())
}

/// Runs an operation. `Ok` carries its output; `Err` carries the reason it failed.
pub fn run(op: &Op) -> Result<String, String> {
    if let Op::UserCreate(name) | Op::UserLock(name) | Op::UserDelete(name) = op {
        check_not_credential(name)?;
    }
    if let Op::UserLock(name) | Op::UserDelete(name) = op {
        check_regular_account(name)?;
    }
    if let Op::UserDelete(name) = op {
        let root = Root::host();
        let accounts = user::passwd(&root).map_err(|e| e.to_string())?;
        let groups = user::group(&root).map_err(|e| e.to_string())?;
        check_not_last_admin(name, &accounts, &groups)?;
    }
    if let Op::UserCreate(name) = op {
        let accounts = user::passwd(&Root::host()).map_err(|e| e.to_string())?;
        if accounts.iter().any(|a| &a.name == name) {
            return Err(format!("the account '{name}' already exists"));
        }
    }
    let out = run_plan(&plan(op))?;
    if let Op::UserDelete(name) = op {
        // An administrator's SUS credential account goes with the administrator.
        let cred = format!("sus-{name}");
        let accounts = user::passwd(&Root::host()).map_err(|e| e.to_string())?;
        if accounts.iter().any(|a| a.name == cred) {
            run_plan(&Plan {
                tool: "userdel",
                args: vec!["--".to_string(), cred],
            })?;
        }
    }
    Ok(out)
}

fn run_plan(plan: &Plan) -> Result<String, String> {
    let path = find_tool(plan.tool).ok_or_else(|| format!("{} is not installed", plan.tool))?;
    let output = Command::new(path)
        .args(&plan.args)
        .env_clear()
        .env("PATH", "/usr/bin")
        .env("LC_ALL", "C.UTF-8")
        .stdin(Stdio::null())
        .output()
        .map_err(|e| format!("cannot run {}: {e}", plan.tool))?;
    let mut text = String::from_utf8_lossy(&output.stdout).into_owned();
    text.push_str(&String::from_utf8_lossy(&output.stderr));
    if output.status.success() {
        Ok(if text.trim().is_empty() {
            "done\n".to_string()
        } else {
            text
        })
    } else {
        Err(format!(
            "{} failed ({}): {}",
            plan.tool,
            output.status,
            text.trim()
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plans_use_fixed_programs_and_end_option_parsing() {
        let p = plan(&Op::ServiceRestart("sshd".into()));
        assert_eq!(p.tool, "systemctl");
        assert_eq!(p.args, ["restart", "--", "sshd.service"]);
        assert_eq!(
            plan(&Op::ServiceStart("a.service".into())).args,
            ["start", "--", "a.service"]
        );
        assert_eq!(
            plan(&Op::UserCreate("alice".into())).args,
            ["-m", "-s", "/bin/bash", "--", "alice"]
        );
        assert_eq!(
            plan(&Op::UserLock("alice".into())).args,
            ["-L", "--", "alice"]
        );
        assert_eq!(
            plan(&Op::UserDelete("alice".into())).args,
            ["-r", "--", "alice"]
        );
        assert_eq!(
            plan(&Op::HostnameSet("xlin".into())).args,
            ["set-hostname", "--", "xlin"]
        );
        assert_eq!(plan(&Op::SystemReboot).args, ["reboot"]);
        assert_eq!(plan(&Op::SystemShutdown).args, ["poweroff"]);
        assert_eq!(plan(&Op::LogShow(None)).args, ["--no-pager", "-n", "200"]);
        assert_eq!(
            plan(&Op::LogShow(Some("sshd".into()))).args,
            ["--no-pager", "-n", "200", "-u", "sshd.service"]
        );
    }

    #[test]
    fn a_missing_account_is_refused_before_anything_runs() {
        // Account lookups read /etc/passwd of the machine running the test, which has no such account.
        let err = run(&Op::UserLock("no-such-xlin-test-account".into())).unwrap_err();
        assert!(err.contains("no account"), "{err}");
    }

    fn pw(name: &str, uid: u32, gid: u32) -> PasswdEntry {
        PasswdEntry {
            name: name.into(),
            uid,
            gid,
            home: String::new(),
            shell: String::new(),
        }
    }

    fn admins_group(members: &[&str]) -> GroupEntry {
        GroupEntry {
            name: ADMIN_GROUP.into(),
            gid: 900,
            members: members.iter().map(|m| (*m).to_string()).collect(),
        }
    }

    #[test]
    fn the_sur_account_is_protected_in_every_operation() {
        for op in [
            Op::UserCreate("sur".into()),
            Op::UserLock("sur".into()),
            Op::UserDelete("sur".into()),
        ] {
            let err = run(&op).unwrap_err();
            assert!(err.contains("protected"), "{op:?}: {err}");
        }
    }

    #[test]
    fn credential_accounts_cannot_be_touched_directly() {
        for op in [
            Op::UserCreate("sus-alice".into()),
            Op::UserLock("sus-alice".into()),
            Op::UserDelete("sus-alice".into()),
        ] {
            let err = run(&op).unwrap_err();
            assert!(err.contains("credential account"), "{op:?}: {err}");
        }
        assert!(is_credential_account("sur") && is_credential_account("sus-bob"));
        assert!(!is_credential_account("susan") && !is_credential_account("sudo"));
    }

    #[test]
    fn the_last_administrator_cannot_be_deleted() {
        let accounts = vec![
            pw("alice", 1000, 1000),
            pw("bob", 1001, 1001),
            pw("sur", 998, 998),
        ];
        let one = vec![admins_group(&["alice"])];
        let err = check_not_last_admin("alice", &accounts, &one).unwrap_err();
        assert!(err.contains("last administrator"), "{err}");
        // a normal user may be deleted, and so may an administrator when another one remains
        assert!(check_not_last_admin("bob", &accounts, &one).is_ok());
        let two = vec![admins_group(&["alice", "bob"])];
        assert!(check_not_last_admin("alice", &accounts, &two).is_ok());
        // system accounts in the group do not count as administrators
        let with_system = vec![admins_group(&["alice", "sur"])];
        assert!(check_not_last_admin("alice", &accounts, &with_system).is_err());
    }

    #[test]
    fn system_accounts_are_refused() {
        let err = run(&Op::UserLock("root".into()));
        // `root` is not a valid account name for the protocol, but the helper must refuse it on its own too.
        assert!(err.unwrap_err().contains("system account"));
    }
}
