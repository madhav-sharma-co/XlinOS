// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The privileged operations. Each one runs a fixed program with arguments that were checked by
//! `xlin_core::privilege::Op::parse`. There is no shell, the environment is cleared and the programs
//! are found only in the system directories listed here.

use std::path::PathBuf;
use std::process::{Command, Stdio};
use xlin_core::privilege::Op;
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
    if let Op::UserLock(name) | Op::UserDelete(name) = op {
        check_regular_account(name)?;
    }
    if let Op::UserCreate(name) = op {
        let accounts = user::passwd(&Root::host()).map_err(|e| e.to_string())?;
        if accounts.iter().any(|a| &a.name == name) {
            return Err(format!("the account '{name}' already exists"));
        }
    }
    let plan = plan(op);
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

    #[test]
    fn system_accounts_are_refused() {
        let err = run(&Op::UserLock("root".into()));
        // `root` is not a valid account name for the protocol, but the helper must refuse it on its own too.
        assert!(err.unwrap_err().contains("system account"));
    }
}
