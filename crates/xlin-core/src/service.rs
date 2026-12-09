// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin service list`: systemd services, read with `systemctl`. Read-only; it never starts or stops anything.

use crate::error::{Error, Result};
use crate::json::{Json, ToJson};
use crate::root::Root;
use std::io::ErrorKind;
use std::process::Command;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Unit {
    pub unit: String,
    pub load: String,
    pub active: String,
    pub sub: String,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ServiceList {
    pub failed_only: bool,
    pub units: Vec<Unit>,
}

/// Parses the output of `systemctl list-units --no-legend --plain`: `UNIT LOAD ACTIVE SUB DESCRIPTION...`.
pub fn parse_list_units(text: &str) -> Vec<Unit> {
    text.lines()
        .filter_map(|line| {
            let mut words = line.split_whitespace().peekable();
            // Without --plain systemctl marks some rows with a bullet; ignore it if it appears.
            if matches!(
                words.peek(),
                Some(&"●") | Some(&"*") | Some(&"○") | Some(&"×")
            ) {
                words.next();
            }
            let unit = words.next()?.to_string();
            let load = words.next()?.to_string();
            let active = words.next()?.to_string();
            let sub = words.next()?.to_string();
            let description = words.collect::<Vec<_>>().join(" ");
            Some(Unit {
                unit,
                load,
                active,
                sub,
                description,
            })
        })
        .collect()
}

/// True when systemd is the running init system (the same test as `sd_booted()`).
pub fn systemd_running(root: &Root) -> bool {
    root.exists("/run/systemd/system")
}

/// Lists services of the running system. With `failed_only`, only those in the `failed` state.
pub fn list(root: &Root, failed_only: bool) -> Result<ServiceList> {
    if !root.is_host() {
        return Err(Error::Unsupported(
            "service information comes from the running system and cannot be read with --root"
                .to_string(),
        ));
    }
    if !systemd_running(root) {
        return Err(Error::Unsupported(
            "systemd is not the running init system on this machine".to_string(),
        ));
    }
    let output = Command::new("systemctl")
        .args([
            "list-units",
            "--type=service",
            "--all",
            "--no-legend",
            "--plain",
            "--no-pager",
        ])
        .env("SYSTEMD_COLORS", "0")
        .output()
        .map_err(|e| match e.kind() {
            ErrorKind::NotFound => {
                Error::Unsupported("the systemctl program was not found".to_string())
            }
            _ => Error::Failed(format!("cannot run systemctl: {e}")),
        })?;
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(Error::Failed(format!(
            "systemctl failed: {}",
            stderr.trim()
        )));
    }
    let mut units = parse_list_units(&String::from_utf8_lossy(&output.stdout));
    if failed_only {
        units.retain(|u| u.active == "failed");
    }
    Ok(ServiceList { failed_only, units })
}

impl ToJson for ServiceList {
    fn to_json(&self) -> Json {
        let units = self
            .units
            .iter()
            .map(|u| {
                Json::obj(vec![
                    ("unit", Json::str(&u.unit)),
                    ("load", Json::str(&u.load)),
                    ("active", Json::str(&u.active)),
                    ("sub", Json::str(&u.sub)),
                    ("description", Json::str(&u.description)),
                ])
            })
            .collect();
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("service list")),
            ("failed_only", Json::Bool(self.failed_only)),
            ("count", Json::Uint(self.units.len() as u64)),
            ("services", Json::Arr(units)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    const SAMPLE: &str = "\
systemd-journald.service loaded active   running Journal Service
sshd.service             loaded active   running OpenSSH Daemon
broken.service           loaded failed   failed  A service that broke
● odd.service            loaded inactive dead    Marked with a bullet
apparmor.service         not-found inactive dead apparmor.service
";

    #[test]
    fn parses_systemctl_output() {
        let units = parse_list_units(SAMPLE);
        assert_eq!(units.len(), 5);
        assert_eq!(
            units[0],
            Unit {
                unit: "systemd-journald.service".into(),
                load: "loaded".into(),
                active: "active".into(),
                sub: "running".into(),
                description: "Journal Service".into()
            }
        );
        assert_eq!(units[2].active, "failed");
        assert_eq!(units[2].description, "A service that broke");
        assert_eq!(units[3].unit, "odd.service", "bullet ignored");
        assert_eq!(units[4].load, "not-found");
    }

    #[test]
    fn ignores_short_and_empty_lines() {
        assert!(parse_list_units("\n  \nonly two\nthree words here\n").is_empty());
    }

    #[test]
    fn a_fixture_root_is_unsupported() {
        let e = list(&fixture(), false).unwrap_err();
        assert!(matches!(e, Error::Unsupported(_)));
        assert_eq!(e.exit_code(), 4);
    }

    #[test]
    fn systemd_detection_follows_the_run_directory() {
        let without = TempTree::new(&[]);
        assert!(!systemd_running(&without.root()));
        let with = TempTree::new(&[("/run/systemd/system/.keep", "")]);
        assert!(systemd_running(&with.root()));
    }

    #[test]
    fn json_counts_services() {
        let list = ServiceList {
            failed_only: true,
            units: parse_list_units(SAMPLE)
                .into_iter()
                .filter(|u| u.active == "failed")
                .collect(),
        };
        let text = list.to_json().render();
        assert!(text.contains("\"failed_only\": true"));
        assert!(text.contains("\"count\": 1"));
        assert!(text.contains("broken.service"));
    }
}
