// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin hardware info`: processor, memory, machine identity and disks.

use crate::json::{Json, ToJson};
use crate::root::{unavailable_json, Root, Unavailable};

#[derive(Debug, Clone, PartialEq)]
pub struct Disk {
    pub name: String,
    pub size_bytes: Option<u64>,
    pub model: Option<String>,
    pub removable: Option<bool>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct HardwareInfo {
    pub cpu_model: Option<String>,
    pub cpu_logical: Option<u64>,
    pub memory_total_bytes: Option<u64>,
    pub memory_available_bytes: Option<u64>,
    pub vendor: Option<String>,
    pub product: Option<String>,
    pub product_version: Option<String>,
    pub bios_version: Option<String>,
    pub bios_date: Option<String>,
    pub disks: Vec<Disk>,
    pub unavailable: Vec<Unavailable>,
}

/// Value of a `Key:   123 kB` line in `/proc/meminfo`, in bytes.
pub fn meminfo_bytes(text: &str, key: &str) -> Option<u64> {
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix(key).and_then(|r| r.strip_prefix(':')) {
            let mut parts = rest.split_whitespace();
            let number: u64 = parts.next()?.parse().ok()?;
            return match parts.next() {
                Some("kB") => number.checked_mul(1024),
                None => Some(number),
                Some(_) => None,
            };
        }
    }
    None
}

/// Model name and number of logical processors from `/proc/cpuinfo`.
pub fn parse_cpuinfo(text: &str) -> (Option<String>, u64) {
    let mut model = None;
    let mut count = 0;
    for line in text.lines() {
        let Some((key, value)) = line.split_once(':') else {
            continue;
        };
        match key.trim() {
            "processor" => count += 1,
            "model name" if model.is_none() => model = Some(value.trim().to_string()),
            _ => {}
        }
    }
    (model, count)
}

/// Virtual devices that are not disks in the sense of this report.
fn is_virtual(name: &str) -> bool {
    name.starts_with("loop") || name.starts_with("ram") || name.starts_with("zram")
}

pub fn info(root: &Root) -> HardwareInfo {
    let mut unavailable = Vec::new();

    let (cpu_model, cpu_logical) = match root.read_note("/proc/cpuinfo", "cpu", &mut unavailable) {
        Some(text) => {
            let (model, count) = parse_cpuinfo(&text);
            (model, if count > 0 { Some(count) } else { None })
        }
        None => (None, None),
    };

    let (memory_total_bytes, memory_available_bytes) =
        match root.read_note("/proc/meminfo", "memory", &mut unavailable) {
            Some(text) => (
                meminfo_bytes(&text, "MemTotal"),
                meminfo_bytes(&text, "MemAvailable"),
            ),
            None => (None, None),
        };

    let mut dmi = |name: &str| {
        root.read_note(&format!("/sys/class/dmi/id/{name}"), name, &mut unavailable)
            .map(|t| t.trim().to_string())
    };
    let vendor = dmi("sys_vendor");
    let product = dmi("product_name");
    let product_version = dmi("product_version");
    let bios_version = dmi("bios_version");
    let bios_date = dmi("bios_date");

    let mut disks = Vec::new();
    match root.list_dir("/sys/block") {
        Ok(names) => {
            for name in names.into_iter().filter(|n| !is_virtual(n)) {
                let size_bytes = root
                    .read(&format!("/sys/block/{name}/size"))
                    .ok()
                    .and_then(|t| t.trim().parse::<u64>().ok())
                    .and_then(|sectors| sectors.checked_mul(512));
                let model = root
                    .read(&format!("/sys/block/{name}/device/model"))
                    .ok()
                    .map(|t| t.trim().to_string())
                    .filter(|t| !t.is_empty());
                let removable = root
                    .read(&format!("/sys/block/{name}/removable"))
                    .ok()
                    .map(|t| t.trim() == "1");
                disks.push(Disk {
                    name,
                    size_bytes,
                    model,
                    removable,
                });
            }
        }
        Err(e) => unavailable.push(Unavailable {
            field: "disks".to_string(),
            reason: e.to_string(),
        }),
    }

    HardwareInfo {
        cpu_model,
        cpu_logical,
        memory_total_bytes,
        memory_available_bytes,
        vendor,
        product,
        product_version,
        bios_version,
        bios_date,
        disks,
        unavailable,
    }
}

impl ToJson for HardwareInfo {
    fn to_json(&self) -> Json {
        let disks = self
            .disks
            .iter()
            .map(|d| {
                Json::obj(vec![
                    ("name", Json::str(&d.name)),
                    ("size_bytes", Json::opt_uint(d.size_bytes)),
                    ("model", Json::opt_str(&d.model)),
                    ("removable", Json::opt_bool(d.removable)),
                ])
            })
            .collect();
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("hardware info")),
            (
                "cpu",
                Json::obj(vec![
                    ("model", Json::opt_str(&self.cpu_model)),
                    ("logical_processors", Json::opt_uint(self.cpu_logical)),
                ]),
            ),
            (
                "memory",
                Json::obj(vec![
                    ("total_bytes", Json::opt_uint(self.memory_total_bytes)),
                    (
                        "available_bytes",
                        Json::opt_uint(self.memory_available_bytes),
                    ),
                ]),
            ),
            (
                "machine",
                Json::obj(vec![
                    ("vendor", Json::opt_str(&self.vendor)),
                    ("product", Json::opt_str(&self.product)),
                    ("product_version", Json::opt_str(&self.product_version)),
                    ("bios_version", Json::opt_str(&self.bios_version)),
                    ("bios_date", Json::opt_str(&self.bios_date)),
                ]),
            ),
            ("disks", Json::Arr(disks)),
            ("unavailable", unavailable_json(&self.unavailable)),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    #[test]
    fn meminfo_units() {
        let text =
            "MemTotal:        8049500 kB\nMemAvailable:    6012000 kB\nHugePages_Total:       4\n";
        assert_eq!(meminfo_bytes(text, "MemTotal"), Some(8049500 * 1024));
        assert_eq!(meminfo_bytes(text, "HugePages_Total"), Some(4));
        assert_eq!(meminfo_bytes(text, "Nope"), None);
        assert_eq!(meminfo_bytes("MemTotal: x kB\n", "MemTotal"), None);
    }

    #[test]
    fn cpuinfo_counts_processors() {
        let (model, n) = parse_cpuinfo(
            "processor\t: 0\nmodel name\t: A B\n\nprocessor\t: 1\nmodel name\t: A B\n",
        );
        assert_eq!(model.as_deref(), Some("A B"));
        assert_eq!(n, 2);
    }

    #[test]
    fn reads_the_fixture() {
        let hw = info(&fixture());
        assert_eq!(
            hw.cpu_model.as_deref(),
            Some("Intel(R) Core(TM) i5-8350U CPU @ 1.70GHz")
        );
        assert_eq!(hw.cpu_logical, Some(4));
        assert_eq!(hw.memory_total_bytes, Some(8049500 * 1024));
        assert_eq!(hw.vendor.as_deref(), Some("Dell Inc."));
        assert_eq!(hw.product.as_deref(), Some("Latitude 7390"));
        assert!(hw.unavailable.is_empty(), "{:?}", hw.unavailable);
        let names: Vec<&str> = hw.disks.iter().map(|d| d.name.as_str()).collect();
        assert_eq!(names, ["nvme0n1", "sda"], "loop devices are not disks");
        assert_eq!(hw.disks[0].size_bytes, Some(500118192 * 512));
        assert_eq!(
            hw.disks[0].model.as_deref(),
            Some("SAMSUNG MZVLB256HAHQ-000L7")
        );
        assert_eq!(hw.disks[0].removable, Some(false));
        assert_eq!(hw.disks[1].removable, Some(true));
    }

    #[test]
    fn missing_sources_are_reported() {
        let tree = TempTree::new(&[]);
        let hw = info(&tree.root());
        assert_eq!(hw.cpu_model, None);
        assert_eq!(hw.memory_total_bytes, None);
        assert!(hw.disks.is_empty());
        let fields: Vec<&str> = hw.unavailable.iter().map(|u| u.field.as_str()).collect();
        for expected in ["cpu", "memory", "sys_vendor", "product_name", "disks"] {
            assert!(
                fields.contains(&expected),
                "{expected} not reported: {fields:?}"
            );
        }
    }
}
