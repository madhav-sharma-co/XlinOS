// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin system info`: operating system, kernel, host name and uptime.

use crate::json::{Json, ToJson};
use crate::root::{unavailable_json, Root, Unavailable};
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq)]
pub struct SystemInfo {
    pub os_name: Option<String>,
    pub os_pretty_name: Option<String>,
    pub os_id: Option<String>,
    pub os_version: Option<String>,
    pub os_build_id: Option<String>,
    pub kernel_release: Option<String>,
    /// True when the kernel release ends in `-xlin`. Says nothing else about the kernel.
    pub kernel_is_xlin: Option<bool>,
    pub kernel_cmdline: Option<String>,
    /// Architecture this `xlin` binary was built for.
    pub architecture: String,
    pub hostname: Option<String>,
    pub uptime_seconds: Option<u64>,
    pub unavailable: Vec<Unavailable>,
}

/// Parses `os-release` text (`KEY=value`, optional quotes, `#` comments).
pub fn parse_os_release(text: &str) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if let Some((key, value)) = line.split_once('=') {
            map.insert(key.trim().to_string(), unquote(value.trim()));
        }
    }
    map
}

fn unquote(value: &str) -> String {
    let bytes = value.as_bytes();
    let quoted = bytes.len() >= 2
        && ((bytes[0] == b'"' && bytes[bytes.len() - 1] == b'"')
            || (bytes[0] == b'\'' && bytes[bytes.len() - 1] == b'\''));
    if !quoted {
        return value.to_string();
    }
    let inner = &value[1..value.len() - 1];
    let mut out = String::new();
    let mut chars = inner.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some(next @ ('"' | '\\' | '$' | '`')) => out.push(next),
                Some(other) => {
                    out.push('\\');
                    out.push(other);
                }
                None => out.push('\\'),
            }
        } else {
            out.push(c);
        }
    }
    out
}

/// Seconds from the first field of `/proc/uptime` (`"8040.37 7800.12"`).
pub fn parse_uptime(text: &str) -> Option<u64> {
    text.split_whitespace()
        .next()?
        .split('.')
        .next()?
        .parse()
        .ok()
}

pub fn info(root: &Root) -> SystemInfo {
    let mut unavailable = Vec::new();

    let os_text = match root.read("/usr/lib/os-release") {
        Ok(text) => Some(text),
        Err(_) => root.read("/etc/os-release").ok(),
    };
    let os = match os_text {
        Some(text) => parse_os_release(&text),
        None => {
            unavailable.push(Unavailable {
                field: "os".to_string(),
                reason: "cannot read /usr/lib/os-release or /etc/os-release".to_string(),
            });
            BTreeMap::new()
        }
    };

    let trimmed = |text: Option<String>| text.map(|t| t.trim().to_string());
    let kernel_release = trimmed(root.read_note(
        "/proc/sys/kernel/osrelease",
        "kernel_release",
        &mut unavailable,
    ));
    let kernel_is_xlin = kernel_release.as_ref().map(|r| r.ends_with("-xlin"));
    let kernel_cmdline =
        trimmed(root.read_note("/proc/cmdline", "kernel_cmdline", &mut unavailable));
    let hostname =
        trimmed(root.read_note("/proc/sys/kernel/hostname", "hostname", &mut unavailable));
    let uptime_seconds = root
        .read_note("/proc/uptime", "uptime_seconds", &mut unavailable)
        .and_then(|t| parse_uptime(&t));

    SystemInfo {
        os_name: os.get("NAME").cloned(),
        os_pretty_name: os.get("PRETTY_NAME").cloned(),
        os_id: os.get("ID").cloned(),
        os_version: os.get("VERSION_ID").or_else(|| os.get("VERSION")).cloned(),
        os_build_id: os.get("BUILD_ID").cloned(),
        kernel_release,
        kernel_is_xlin,
        kernel_cmdline,
        architecture: std::env::consts::ARCH.to_string(),
        hostname,
        uptime_seconds,
        unavailable,
    }
}

impl ToJson for SystemInfo {
    fn to_json(&self) -> Json {
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("system info")),
            (
                "os",
                Json::obj(vec![
                    ("name", Json::opt_str(&self.os_name)),
                    ("pretty_name", Json::opt_str(&self.os_pretty_name)),
                    ("id", Json::opt_str(&self.os_id)),
                    ("version", Json::opt_str(&self.os_version)),
                    ("build_id", Json::opt_str(&self.os_build_id)),
                ]),
            ),
            (
                "kernel",
                Json::obj(vec![
                    ("release", Json::opt_str(&self.kernel_release)),
                    ("is_xlin", Json::opt_bool(self.kernel_is_xlin)),
                    ("cmdline", Json::opt_str(&self.kernel_cmdline)),
                ]),
            ),
            ("architecture", Json::str(&self.architecture)),
            ("hostname", Json::opt_str(&self.hostname)),
            ("uptime_seconds", Json::opt_uint(self.uptime_seconds)),
            ("unavailable", unavailable_json(&self.unavailable)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    #[test]
    fn os_release_parsing() {
        let map = parse_os_release(
            "# c\nNAME=\"XlinOS\"\nID=xlinos\nPRETTY_NAME='a b'\nX=\"q\\\"r\\\\s\"\n\nBAD LINE\n",
        );
        assert_eq!(map["NAME"], "XlinOS");
        assert_eq!(map["ID"], "xlinos");
        assert_eq!(map["PRETTY_NAME"], "a b");
        assert_eq!(map["X"], "q\"r\\s");
        assert!(!map.contains_key("BAD LINE"));
    }

    #[test]
    fn uptime_parsing() {
        assert_eq!(parse_uptime("8040.37 7800.12\n"), Some(8040));
        assert_eq!(parse_uptime(""), None);
        assert_eq!(parse_uptime("abc"), None);
    }

    #[test]
    fn reads_the_fixture() {
        let info = info(&fixture());
        assert_eq!(info.os_name.as_deref(), Some("XlinOS"));
        assert_eq!(info.os_id.as_deref(), Some("xlinos"));
        assert_eq!(info.os_build_id.as_deref(), Some("live-test"));
        assert_eq!(info.kernel_release.as_deref(), Some("6.18.64-xlin"));
        assert_eq!(info.kernel_is_xlin, Some(true));
        assert_eq!(info.hostname.as_deref(), Some("xlin"));
        assert_eq!(info.uptime_seconds, Some(8040));
        assert!(info.kernel_cmdline.unwrap().contains("archisolabel=XLINOS"));
        assert!(info.unavailable.is_empty());
    }

    #[test]
    fn falls_back_to_etc_os_release_and_detects_other_kernels() {
        let tree = TempTree::new(&[
            ("/etc/os-release", "NAME=Other\nVERSION_ID=3\n"),
            ("/proc/sys/kernel/osrelease", "6.1.0-generic\n"),
        ]);
        let info = info(&tree.root());
        assert_eq!(info.os_name.as_deref(), Some("Other"));
        assert_eq!(info.os_version.as_deref(), Some("3"));
        assert_eq!(info.kernel_is_xlin, Some(false));
    }

    #[test]
    fn missing_files_are_reported_not_invented() {
        let tree = TempTree::new(&[]);
        let info = info(&tree.root());
        assert_eq!(info.os_name, None);
        assert_eq!(info.kernel_release, None);
        assert_eq!(info.kernel_is_xlin, None);
        assert_eq!(info.uptime_seconds, None);
        let fields: Vec<&str> = info.unavailable.iter().map(|u| u.field.as_str()).collect();
        for expected in [
            "os",
            "kernel_release",
            "kernel_cmdline",
            "hostname",
            "uptime_seconds",
        ] {
            assert!(
                fields.contains(&expected),
                "{expected} not reported: {fields:?}"
            );
        }
    }

    #[test]
    fn json_has_the_documented_shape() {
        let text = info(&fixture()).to_json().render();
        assert!(text.contains("\"schema\": 1"));
        assert!(text.contains("\"command\": \"system info\""));
        assert!(text.contains("\"is_xlin\": true"));
        assert!(text.contains("\"unavailable\": {}"));
    }
}
