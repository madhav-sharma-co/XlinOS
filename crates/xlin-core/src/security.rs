// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin security status`: which Linux security modules are active and how the kernel is hardened.
//! Read-only. A setting this kernel does not expose is reported as unavailable, never assumed.

use crate::json::{Json, ToJson};
use crate::root::{unavailable_json, Root, Unavailable};

/// Kernel settings shown by the report, as (name shown, file under `/proc/sys`).
pub const HARDENING: [(&str, &str); 6] = [
    ("kernel.kptr_restrict", "/proc/sys/kernel/kptr_restrict"),
    ("kernel.dmesg_restrict", "/proc/sys/kernel/dmesg_restrict"),
    (
        "kernel.randomize_va_space",
        "/proc/sys/kernel/randomize_va_space",
    ),
    (
        "kernel.yama.ptrace_scope",
        "/proc/sys/kernel/yama/ptrace_scope",
    ),
    (
        "kernel.unprivileged_bpf_disabled",
        "/proc/sys/kernel/unprivileged_bpf_disabled",
    ),
    (
        "kernel.modules_disabled",
        "/proc/sys/kernel/modules_disabled",
    ),
];

#[derive(Debug, Clone, PartialEq)]
pub struct SecurityStatus {
    pub lsm: Option<Vec<String>>,
    pub apparmor_enabled: Option<bool>,
    /// `none`, `integrity` or `confidentiality`.
    pub lockdown: Option<String>,
    pub module_sig_enforce: Option<bool>,
    pub hardening: Vec<(String, Option<String>)>,
    pub unavailable: Vec<Unavailable>,
}

/// The mode in brackets in `none [integrity] confidentiality`.
pub fn parse_lockdown(text: &str) -> Option<String> {
    let start = text.find('[')?;
    let end = text[start..].find(']')? + start;
    Some(text[start + 1..end].to_string())
}

fn parse_yn(text: &str) -> Option<bool> {
    match text.trim() {
        "Y" | "y" | "1" => Some(true),
        "N" | "n" | "0" => Some(false),
        _ => None,
    }
}

pub fn status(root: &Root) -> SecurityStatus {
    let mut unavailable = Vec::new();

    let lsm = root
        .read_note("/sys/kernel/security/lsm", "lsm", &mut unavailable)
        .map(|t| {
            t.trim()
                .split(',')
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .collect()
        });
    let apparmor_enabled = root
        .read_note(
            "/sys/module/apparmor/parameters/enabled",
            "apparmor",
            &mut unavailable,
        )
        .and_then(|t| parse_yn(&t));
    let lockdown = root
        .read_note(
            "/sys/kernel/security/lockdown",
            "lockdown",
            &mut unavailable,
        )
        .and_then(|t| parse_lockdown(&t));
    let module_sig_enforce = root
        .read_note(
            "/sys/module/module/parameters/sig_enforce",
            "module_sig_enforce",
            &mut unavailable,
        )
        .and_then(|t| parse_yn(&t));

    let hardening = HARDENING
        .iter()
        .map(|(name, path)| {
            (
                name.to_string(),
                root.read_note(path, name, &mut unavailable)
                    .map(|t| t.trim().to_string()),
            )
        })
        .collect();

    SecurityStatus {
        lsm,
        apparmor_enabled,
        lockdown,
        module_sig_enforce,
        hardening,
        unavailable,
    }
}

impl ToJson for SecurityStatus {
    fn to_json(&self) -> Json {
        let lsm = self
            .lsm
            .as_ref()
            .map_or(Json::Null, |l| Json::Arr(l.iter().map(Json::str).collect()));
        let hardening = Json::Obj(
            self.hardening
                .iter()
                .map(|(k, v)| (k.clone(), Json::opt_str(v)))
                .collect(),
        );
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("security status")),
            ("lsm", lsm),
            (
                "apparmor",
                Json::obj(vec![("enabled", Json::opt_bool(self.apparmor_enabled))]),
            ),
            (
                "lockdown",
                Json::obj(vec![("mode", Json::opt_str(&self.lockdown))]),
            ),
            (
                "module_signature_enforced",
                Json::opt_bool(self.module_sig_enforce),
            ),
            ("hardening", hardening),
            ("unavailable", unavailable_json(&self.unavailable)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    #[test]
    fn lockdown_parsing() {
        assert_eq!(
            parse_lockdown("[none] integrity confidentiality\n").as_deref(),
            Some("none")
        );
        assert_eq!(
            parse_lockdown("none [integrity] confidentiality").as_deref(),
            Some("integrity")
        );
        assert_eq!(parse_lockdown("garbage"), None);
        assert_eq!(parse_lockdown("]x["), None);
    }

    #[test]
    fn reads_the_fixture() {
        let s = status(&fixture());
        assert_eq!(
            s.lsm.as_deref().unwrap(),
            [
                "capability",
                "landlock",
                "lockdown",
                "yama",
                "apparmor",
                "bpf"
            ]
        );
        assert_eq!(s.apparmor_enabled, Some(true));
        assert_eq!(s.lockdown.as_deref(), Some("none"));
        assert_eq!(s.module_sig_enforce, Some(false));
        assert_eq!(s.hardening.len(), HARDENING.len());
        assert_eq!(
            s.hardening[0],
            ("kernel.kptr_restrict".to_string(), Some("1".to_string()))
        );
        assert!(s.unavailable.is_empty(), "{:?}", s.unavailable);
    }

    #[test]
    fn a_kernel_without_these_files_reports_unavailable() {
        let tree = TempTree::new(&[("/proc/sys/kernel/kptr_restrict", "2\n")]);
        let s = status(&tree.root());
        assert_eq!(s.lsm, None);
        assert_eq!(s.apparmor_enabled, None);
        assert_eq!(s.lockdown, None);
        assert_eq!(s.hardening[0].1.as_deref(), Some("2"));
        assert_eq!(s.hardening[1].1, None);
        let fields: Vec<&str> = s.unavailable.iter().map(|u| u.field.as_str()).collect();
        for expected in [
            "lsm",
            "apparmor",
            "lockdown",
            "module_sig_enforce",
            "kernel.dmesg_restrict",
        ] {
            assert!(
                fields.contains(&expected),
                "{expected} not reported: {fields:?}"
            );
        }
        assert!(!fields.contains(&"kernel.kptr_restrict"));
    }

    #[test]
    fn json_keeps_missing_values_null() {
        let tree = TempTree::new(&[]);
        let text = status(&tree.root()).to_json().render();
        assert!(text.contains("\"lsm\": null"));
        assert!(text.contains("\"mode\": null"));
    }
}
