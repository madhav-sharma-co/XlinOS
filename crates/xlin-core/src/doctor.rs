// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin doctor`: a checklist of the system's health. Every line carries the evidence it is based on.
//! Read-only.

use crate::error::Error;
use crate::json::{Json, ToJson};
use crate::root::Root;
use crate::{hardware, security, service, system};
use std::process::Command;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Level {
    Ok,
    Warning,
    Error,
}

impl Level {
    pub fn as_str(self) -> &'static str {
        match self {
            Level::Ok => "ok",
            Level::Warning => "warning",
            Level::Error => "error",
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Check {
    pub id: &'static str,
    pub level: Level,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Report {
    pub checks: Vec<Check>,
}

impl Report {
    pub fn count(&self, level: Level) -> usize {
        self.checks.iter().filter(|c| c.level == level).count()
    }

    /// `xlin doctor` exits with failure only when a check found an error, not for warnings.
    pub fn has_errors(&self) -> bool {
        self.count(Level::Error) > 0
    }
}

fn check(id: &'static str, level: Level, message: impl Into<String>) -> Check {
    Check {
        id,
        level,
        message: message.into(),
    }
}

/// Percentage used on the file system, from `df -Pk` output (`Filesystem 1024-blocks Used Available Capacity Mounted on`).
pub fn parse_df_percent(text: &str) -> Option<u32> {
    let line = text.lines().nth(1)?;
    line.split_whitespace()
        .nth(4)?
        .trim_end_matches('%')
        .parse()
        .ok()
}

fn root_fs_percent() -> Result<u32, String> {
    let output = Command::new("df")
        .args(["-Pk", "/"])
        .output()
        .map_err(|e| format!("cannot run df: {e}"))?;
    if !output.status.success() {
        return Err("df failed".to_string());
    }
    parse_df_percent(&String::from_utf8_lossy(&output.stdout))
        .ok_or_else(|| "cannot read the df output".to_string())
}

pub fn run(root: &Root) -> Report {
    let mut checks = Vec::new();
    let sys = system::info(root);

    // Operating system identity.
    match &sys.os_name {
        Some(name) => checks.push(check(
            "os",
            Level::Ok,
            format!("operating system is {name}"),
        )),
        None => checks.push(check(
            "os",
            Level::Error,
            "cannot read the operating system name from os-release",
        )),
    }

    // Kernel identity.
    match (&sys.kernel_release, sys.kernel_is_xlin) {
        (Some(release), Some(true)) => checks.push(check(
            "kernel",
            Level::Ok,
            format!("kernel is an Xlin kernel ({release})"),
        )),
        (Some(release), _) => checks.push(check(
            "kernel",
            Level::Warning,
            format!("kernel {release} is not an Xlin kernel"),
        )),
        (None, _) => checks.push(check(
            "kernel",
            Level::Error,
            "cannot read the kernel release",
        )),
    }

    // Kernel taint.
    match root
        .read("/proc/sys/kernel/tainted")
        .map(|t| t.trim().to_string())
    {
        Ok(v) if v == "0" => checks.push(check("taint", Level::Ok, "kernel is not tainted")),
        Ok(v) => checks.push(check(
            "taint",
            Level::Warning,
            format!("kernel is tainted (taint flags value {v})"),
        )),
        Err(e) => checks.push(check(
            "taint",
            Level::Warning,
            format!("cannot check the kernel taint flags: {e}"),
        )),
    }

    // Security modules.
    let sec = security::status(root);
    match &sec.lsm {
        Some(lsm) => checks.push(check(
            "lsm",
            Level::Ok,
            format!(
                "{} security modules are active (see: xlin security status)",
                lsm.len()
            ),
        )),
        None => checks.push(check(
            "lsm",
            Level::Warning,
            "cannot read the list of active security modules (/sys/kernel/security/lsm)",
        )),
    }
    match sec.apparmor_enabled {
        Some(true) => checks.push(check("apparmor", Level::Ok, "AppArmor is enabled")),
        Some(false) => checks.push(check(
            "apparmor",
            Level::Warning,
            "AppArmor is built in but disabled",
        )),
        None => checks.push(check(
            "apparmor",
            Level::Warning,
            "cannot tell whether AppArmor is enabled",
        )),
    }
    match sec.lockdown.as_deref() {
        Some("none") => checks.push(check(
            "lockdown",
            Level::Warning,
            "kernel lockdown mode is \"none\" (development configuration)",
        )),
        Some(mode) => checks.push(check(
            "lockdown",
            Level::Ok,
            format!("kernel lockdown mode is \"{mode}\""),
        )),
        None => checks.push(check(
            "lockdown",
            Level::Warning,
            "cannot read the kernel lockdown mode",
        )),
    }

    // Failed systemd services.
    match service::list(root, true) {
        Ok(list) if list.units.is_empty() => {
            checks.push(check("services", Level::Ok, "no failed systemd services"))
        }
        Ok(list) => {
            let names: Vec<&str> = list.units.iter().map(|u| u.unit.as_str()).collect();
            checks.push(check(
                "services",
                Level::Error,
                format!(
                    "{} failed systemd service(s): {}",
                    names.len(),
                    names.join(", ")
                ),
            ));
        }
        Err(Error::Unsupported(why)) => checks.push(check(
            "services",
            Level::Warning,
            format!("service check skipped: {why}"),
        )),
        Err(e) => checks.push(check(
            "services",
            Level::Warning,
            format!("cannot check services: {e}"),
        )),
    }

    // Disk space on the root file system (needs the running system).
    if root.is_host() {
        match root_fs_percent() {
            Ok(p) if p >= 98 => checks.push(check(
                "disk",
                Level::Error,
                format!("the root file system is {p}% full"),
            )),
            Ok(p) if p >= 90 => checks.push(check(
                "disk",
                Level::Warning,
                format!("the root file system is {p}% full"),
            )),
            Ok(p) => checks.push(check(
                "disk",
                Level::Ok,
                format!("the root file system is {p}% full"),
            )),
            Err(e) => checks.push(check(
                "disk",
                Level::Warning,
                format!("cannot check disk space: {e}"),
            )),
        }
    } else {
        checks.push(check(
            "disk",
            Level::Warning,
            "disk space check skipped: only available on the running system",
        ));
    }

    // Memory.
    let hw = hardware::info(root);
    match (hw.memory_total_bytes, hw.memory_available_bytes) {
        (Some(total), Some(avail)) if total > 0 => {
            let percent = avail * 100 / total;
            if percent < 10 {
                checks.push(check(
                    "memory",
                    Level::Warning,
                    format!("only {percent}% of memory is available"),
                ));
            } else {
                checks.push(check(
                    "memory",
                    Level::Ok,
                    format!("{percent}% of memory is available"),
                ));
            }
        }
        _ => checks.push(check(
            "memory",
            Level::Warning,
            "cannot read the available memory",
        )),
    }

    Report { checks }
}

impl ToJson for Report {
    fn to_json(&self) -> Json {
        let checks = self
            .checks
            .iter()
            .map(|c| {
                Json::obj(vec![
                    ("id", Json::str(c.id)),
                    ("level", Json::str(c.level.as_str())),
                    ("message", Json::str(&c.message)),
                ])
            })
            .collect();
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("doctor")),
            (
                "summary",
                Json::obj(vec![
                    ("ok", Json::Uint(self.count(Level::Ok) as u64)),
                    ("warning", Json::Uint(self.count(Level::Warning) as u64)),
                    ("error", Json::Uint(self.count(Level::Error) as u64)),
                ]),
            ),
            ("checks", Json::Arr(checks)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    fn level_of(report: &Report, id: &str) -> Level {
        report
            .checks
            .iter()
            .find(|c| c.id == id)
            .unwrap_or_else(|| panic!("no check {id}"))
            .level
    }

    #[test]
    fn df_parsing() {
        let text = "Filesystem     1024-blocks    Used Available Capacity Mounted on\n/dev/sda1         98298500 5000000  88298500       6% /\n";
        assert_eq!(parse_df_percent(text), Some(6));
        assert_eq!(parse_df_percent("Filesystem\n"), None);
        assert_eq!(parse_df_percent("h\nfs 1 2 3 x /\n"), None);
    }

    #[test]
    fn fixture_report() {
        let report = run(&fixture());
        assert_eq!(level_of(&report, "os"), Level::Ok);
        assert_eq!(level_of(&report, "kernel"), Level::Ok);
        assert_eq!(level_of(&report, "taint"), Level::Ok);
        assert_eq!(level_of(&report, "lsm"), Level::Ok);
        assert_eq!(level_of(&report, "apparmor"), Level::Ok);
        assert_eq!(
            level_of(&report, "lockdown"),
            Level::Warning,
            "lockdown none is a development setting"
        );
        assert_eq!(
            level_of(&report, "services"),
            Level::Warning,
            "a fixture cannot be asked about systemd"
        );
        assert_eq!(level_of(&report, "disk"), Level::Warning);
        assert_eq!(level_of(&report, "memory"), Level::Ok);
        assert!(!report.has_errors());
    }

    #[test]
    fn empty_system_has_errors_not_made_up_values() {
        let tree = TempTree::new(&[]);
        let report = run(&tree.root());
        assert_eq!(level_of(&report, "os"), Level::Error);
        assert_eq!(level_of(&report, "kernel"), Level::Error);
        assert!(report.has_errors());
        assert_eq!(report.count(Level::Ok), 0);
    }

    #[test]
    fn other_kernel_taint_and_low_memory_are_warnings() {
        let tree = TempTree::new(&[
            ("/usr/lib/os-release", "NAME=Other\n"),
            ("/proc/sys/kernel/osrelease", "6.1.0-generic\n"),
            ("/proc/sys/kernel/tainted", "4096\n"),
            ("/proc/meminfo", "MemTotal: 1000 kB\nMemAvailable: 50 kB\n"),
        ]);
        let report = run(&tree.root());
        assert_eq!(level_of(&report, "kernel"), Level::Warning);
        assert_eq!(level_of(&report, "taint"), Level::Warning);
        assert_eq!(level_of(&report, "memory"), Level::Warning);
        assert!(report.checks.iter().any(|c| c.message.contains("4096")));
        assert!(!report.has_errors());
    }

    #[test]
    fn json_summary_counts_match() {
        let report = run(&fixture());
        let text = report.to_json().render();
        assert!(text.contains(&format!("\"ok\": {}", report.count(Level::Ok))));
        assert!(text.contains(&format!("\"warning\": {}", report.count(Level::Warning))));
        assert!(text.contains("\"error\": 0"));
    }
}
