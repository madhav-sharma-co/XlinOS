// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin process list`: running processes, read from `/proc`. Read-only.

use crate::error::Result;
use crate::json::{Json, ToJson};
use crate::root::Root;
use crate::user;
use std::collections::HashMap;

#[derive(Debug, Clone, PartialEq)]
pub struct Process {
    pub pid: u32,
    pub ppid: u32,
    /// Account name, or `None` when the number has no entry in `/etc/passwd`.
    pub user: Option<String>,
    pub uid: Option<u32>,
    /// One letter as in `/proc/PID/stat` (`R` running, `S` sleeping, `Z` zombie, ...).
    pub state: String,
    pub rss_bytes: Option<u64>,
    /// The command line, or `[name]` for a kernel thread.
    pub command: String,
}

/// Process name, state letter and parent from a `/proc/PID/stat` line. The name may itself contain
/// spaces and parentheses, so it is delimited by the first `(` and the last `)`.
pub fn parse_stat(text: &str) -> Option<(String, String, u32)> {
    let open = text.find('(')?;
    let close = text.rfind(')')?;
    if close < open {
        return None;
    }
    let comm = text[open + 1..close].to_string();
    let mut rest = text[close + 1..].split_whitespace();
    let state = rest.next()?.to_string();
    let ppid = rest.next()?.parse().ok()?;
    Some((comm, state, ppid))
}

/// Real uid and resident memory (bytes) from `/proc/PID/status`.
pub fn parse_status(text: &str) -> (Option<u32>, Option<u64>) {
    let mut uid = None;
    let mut rss = None;
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("Uid:") {
            uid = rest.split_whitespace().next().and_then(|v| v.parse().ok());
        } else if let Some(rest) = line.strip_prefix("VmRSS:") {
            rss = rest
                .split_whitespace()
                .next()
                .and_then(|v| v.parse::<u64>().ok())
                .and_then(|kb| kb.checked_mul(1024));
        }
    }
    (uid, rss)
}

/// Joins the NUL-separated `cmdline`; empty for kernel threads and zombies.
pub fn parse_cmdline(text: &str) -> String {
    text.split('\0')
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn list(root: &Root) -> Result<Vec<Process>> {
    let entries = root.list_dir("/proc")?;
    let names: HashMap<u32, String> = match user::passwd(root) {
        Ok(users) => users.into_iter().map(|u| (u.uid, u.name)).collect(),
        Err(_) => HashMap::new(),
    };

    let mut pids: Vec<u32> = entries.iter().filter_map(|e| e.parse().ok()).collect();
    pids.sort_unstable();

    let mut out = Vec::new();
    for pid in pids {
        // A process can exit while it is being read; skip it instead of failing the whole listing.
        let Ok(stat) = root.read(&format!("/proc/{pid}/stat")) else {
            continue;
        };
        let Some((comm, state, ppid)) = parse_stat(&stat) else {
            continue;
        };
        let (uid, rss_bytes) = root
            .read(&format!("/proc/{pid}/status"))
            .map(|t| parse_status(&t))
            .unwrap_or((None, None));
        let cmdline = root
            .read(&format!("/proc/{pid}/cmdline"))
            .map(|t| parse_cmdline(&t))
            .unwrap_or_default();
        let command = if cmdline.is_empty() {
            format!("[{comm}]")
        } else {
            cmdline
        };
        let user = uid.and_then(|u| names.get(&u).cloned());
        out.push(Process {
            pid,
            ppid,
            user,
            uid,
            state,
            rss_bytes,
            command,
        });
    }
    Ok(out)
}

/// The JSON for `xlin process list`.
pub struct ProcessList(pub Vec<Process>);

impl ToJson for ProcessList {
    fn to_json(&self) -> Json {
        let items = self
            .0
            .iter()
            .map(|p| {
                Json::obj(vec![
                    ("pid", Json::Uint(p.pid.into())),
                    ("ppid", Json::Uint(p.ppid.into())),
                    ("user", Json::opt_str(&p.user)),
                    ("uid", Json::opt_uint(p.uid.map(Into::into))),
                    ("state", Json::str(&p.state)),
                    ("rss_bytes", Json::opt_uint(p.rss_bytes)),
                    ("command", Json::str(&p.command)),
                ])
            })
            .collect();
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("process list")),
            ("count", Json::Uint(self.0.len() as u64)),
            ("processes", Json::Arr(items)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    #[test]
    fn stat_with_awkward_names() {
        assert_eq!(
            parse_stat("1 (systemd) S 0 1"),
            Some(("systemd".into(), "S".into(), 0))
        );
        assert_eq!(
            parse_stat("700 (weird) (name) Z 1 700"),
            Some(("weird) (name".into(), "Z".into(), 1))
        );
        assert_eq!(parse_stat("garbage"), None);
        assert_eq!(parse_stat("1 (x"), None);
        assert_eq!(parse_stat("1 (x) S"), None);
    }

    #[test]
    fn status_and_cmdline() {
        assert_eq!(
            parse_status("Uid:\t1000\t1\t1\t1\nVmRSS:\t   2048 kB\n"),
            (Some(1000), Some(2048 * 1024))
        );
        assert_eq!(parse_status("Name:\tkthreadd\n"), (None, None));
        assert_eq!(parse_cmdline("xlin\0process\0list\0"), "xlin process list");
        assert_eq!(parse_cmdline(""), "");
    }

    #[test]
    fn lists_the_fixture_in_pid_order() {
        let procs = list(&fixture()).unwrap();
        let pids: Vec<u32> = procs.iter().map(|p| p.pid).collect();
        assert_eq!(pids, [1, 2, 412, 520, 700]);

        let init = &procs[0];
        assert_eq!(
            (init.ppid, init.state.as_str(), init.user.as_deref()),
            (0, "S", Some("root"))
        );
        assert_eq!(init.command, "/sbin/init");
        assert_eq!(init.rss_bytes, Some(17520 * 1024));

        let kthread = &procs[1];
        assert_eq!(kthread.command, "[kthreadd]");
        assert_eq!(kthread.rss_bytes, None);

        let xlin = &procs[3];
        assert_eq!(xlin.command, "xlin process list");
        assert_eq!(xlin.user.as_deref(), Some("xlin"));
        assert_eq!(xlin.ppid, 412);

        let zombie = &procs[4];
        assert_eq!(zombie.command, "[weird) (name]");
        assert_eq!(
            (zombie.state.as_str(), zombie.user.as_deref(), zombie.uid),
            ("Z", None, Some(4242))
        );
    }

    #[test]
    fn unreadable_or_odd_entries_are_skipped_not_fatal() {
        let tree = TempTree::new(&[
            ("/proc/5/stat", "5 (ok) S 1 5\n"),
            ("/proc/6/status", "Uid:\t0\t0\t0\t0\n"), // no stat file: skipped
            ("/proc/7/stat", "nonsense\n"),           // unparsable: skipped
            ("/proc/self/stat", "ignored\n"),         // not a pid
        ]);
        let procs = list(&tree.root()).unwrap();
        assert_eq!(procs.len(), 1);
        assert_eq!(procs[0].pid, 5);
        assert_eq!(procs[0].user, None);
    }

    #[test]
    fn missing_proc_is_an_error() {
        let tree = TempTree::new(&[]);
        assert!(list(&tree.root()).is_err());
    }

    #[test]
    fn json_lists_every_process() {
        let text = ProcessList(list(&fixture()).unwrap()).to_json().render();
        assert!(text.contains("\"count\": 5"));
        assert!(text.contains("\"command\": \"[weird) (name]\""));
    }
}
