// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Human-readable output. Each function returns text; printing is done by the caller.

use crate::style::Style;
use xlin_core::doctor::{self, Level};
use xlin_core::hardware::HardwareInfo;
use xlin_core::process::Process;
use xlin_core::security::SecurityStatus;
use xlin_core::service::ServiceList;
use xlin_core::system::SystemInfo;
use xlin_core::user::UserInfo;
use xlin_core::Unavailable;

const LABEL: usize = 18;

fn row(label: &str, value: &str) -> String {
    format!("{label:<LABEL$}{value}\n")
}

/// `1.5 GiB`, `512.0 MiB`, one decimal, integer arithmetic.
pub fn format_bytes(bytes: u64) -> String {
    const MIB: u64 = 1 << 20;
    const GIB: u64 = 1 << 30;
    const TIB: u64 = 1 << 40;
    let (unit, name) = if bytes >= TIB {
        (TIB, "TiB")
    } else if bytes >= GIB {
        (GIB, "GiB")
    } else {
        (MIB, "MiB")
    };
    let tenths = (u128::from(bytes) * 10 + u128::from(unit) / 2) / u128::from(unit);
    format!("{}.{} {name}", tenths / 10, tenths % 10)
}

/// `2 d 3 h 4 min`, `5 min`, `42 s`.
pub fn format_uptime(seconds: u64) -> String {
    let (d, h, m) = (
        seconds / 86_400,
        seconds % 86_400 / 3_600,
        seconds % 3_600 / 60,
    );
    if d > 0 {
        format!("{d} d {h} h {m} min")
    } else if h > 0 {
        format!("{h} h {m} min")
    } else if m > 0 {
        format!("{m} min")
    } else {
        format!("{seconds} s")
    }
}

fn or_unavailable(value: &Option<String>) -> String {
    value.clone().unwrap_or_else(|| "unavailable".to_string())
}

fn notes(style: &Style, list: &[Unavailable]) -> String {
    if list.is_empty() {
        return String::new();
    }
    let mut out = format!("\n{}\n", style.blue("Why some values are unavailable:"));
    for n in list {
        out.push_str(&format!("  {}: {}\n", n.field, n.reason));
    }
    out
}

pub fn system_info(style: &Style, info: &SystemInfo) -> String {
    let mut out = String::new();
    let os = match (&info.os_pretty_name, &info.os_name) {
        (Some(pretty), _) => pretty.clone(),
        (None, Some(name)) => match &info.os_version {
            Some(v) => format!("{name} {v}"),
            None => name.clone(),
        },
        (None, None) => "unavailable".to_string(),
    };
    out.push_str(&row("Operating system", &os));
    if let Some(build) = &info.os_build_id {
        out.push_str(&row("Build", build));
    }
    let kernel = match (&info.kernel_release, info.kernel_is_xlin) {
        (Some(r), Some(true)) => format!("{r} (Xlin kernel)"),
        (Some(r), _) => format!("{r} (not an Xlin kernel)"),
        (None, _) => "unavailable".to_string(),
    };
    out.push_str(&row("Kernel", &kernel));
    out.push_str(&row("Architecture", &info.architecture));
    out.push_str(&row("Host name", &or_unavailable(&info.hostname)));
    out.push_str(&row(
        "Uptime",
        &info
            .uptime_seconds
            .map_or_else(|| "unavailable".to_string(), format_uptime),
    ));
    out.push_str(&notes(style, &info.unavailable));
    out
}

pub fn hardware_info(style: &Style, info: &HardwareInfo) -> String {
    let mut out = String::new();
    let machine = match (&info.vendor, &info.product) {
        (Some(v), Some(p)) => format!("{v} {p}"),
        (None, Some(p)) => p.clone(),
        (Some(v), None) => v.clone(),
        (None, None) => "unavailable".to_string(),
    };
    out.push_str(&row("Machine", &machine));
    let bios = match (&info.bios_version, &info.bios_date) {
        (Some(v), Some(d)) => format!("{v} ({d})"),
        (Some(v), None) => v.clone(),
        _ => "unavailable".to_string(),
    };
    out.push_str(&row("Firmware", &bios));
    let cpu = match (&info.cpu_model, info.cpu_logical) {
        (Some(m), Some(n)) => format!("{m} ({n} logical)"),
        (Some(m), None) => m.clone(),
        (None, Some(n)) => format!("{n} logical processors"),
        (None, None) => "unavailable".to_string(),
    };
    out.push_str(&row("Processor", &cpu));
    let mem = match (info.memory_total_bytes, info.memory_available_bytes) {
        (Some(t), Some(a)) => format!("{} total, {} available", format_bytes(t), format_bytes(a)),
        (Some(t), None) => format!("{} total", format_bytes(t)),
        _ => "unavailable".to_string(),
    };
    out.push_str(&row("Memory", &mem));
    if info.disks.is_empty() {
        out.push_str(&row("Disks", "none found"));
    } else {
        out.push_str("Disks\n");
        for d in &info.disks {
            let size = d
                .size_bytes
                .map_or_else(|| "unknown size".to_string(), format_bytes);
            let mut line = format!("  {:<16}{size:<12}", d.name);
            if let Some(model) = &d.model {
                line.push_str(model);
            }
            if d.removable == Some(true) {
                line.push_str(" (removable)");
            }
            out.push_str(line.trim_end());
            out.push('\n');
        }
    }
    out.push_str(&notes(style, &info.unavailable));
    out
}

fn session_text(remaining: Option<u64>) -> String {
    match remaining {
        Some(seconds) => format!("active, {} min left", seconds.div_ceil(60)),
        None => "inactive".to_string(),
    }
}

pub fn user_info(info: &UserInfo) -> String {
    let mut out = String::new();
    let name = match (&info.name, info.is_current) {
        (Some(n), true) => format!("{n} (you)"),
        (Some(n), false) => n.clone(),
        (None, _) => "no account name for this number".to_string(),
    };
    out.push_str(&row("User", &name));
    out.push_str(&row("User number", &info.uid.to_string()));
    out.push_str(&row("Group number", &info.gid.to_string()));
    out.push_str(&row("Home", &or_unavailable(&info.home)));
    out.push_str(&row("Shell", &or_unavailable(&info.shell)));
    out.push_str(&row("Groups", &info.groups.join(", ")));
    let level = match info.level_name() {
        "root" => "root",
        "sur" => "root (SUR session)",
        "sus" => "administrator (SUS session)",
        _ => "normal user",
    };
    out.push_str(&row("Privilege level", level));
    out.push_str(&row("SUS session", &session_text(info.sus_remaining)));
    out.push_str(&row("SUR session", &session_text(info.sur_remaining)));
    out
}

pub fn service_list(style: &Style, list: &ServiceList) -> String {
    if list.units.is_empty() {
        return if list.failed_only {
            "No failed services.\n".to_string()
        } else {
            "No services found.\n".to_string()
        };
    }
    let unit_w = list
        .units
        .iter()
        .map(|u| u.unit.len())
        .max()
        .unwrap_or(4)
        .max(4);
    let active_w = list
        .units
        .iter()
        .map(|u| u.active.len())
        .max()
        .unwrap_or(6)
        .max(6);
    let sub_w = list
        .units
        .iter()
        .map(|u| u.sub.len())
        .max()
        .unwrap_or(3)
        .max(3);
    let mut out = style.blue(&format!(
        "{:<unit_w$}  {:<active_w$}  {:<sub_w$}  DESCRIPTION",
        "UNIT", "ACTIVE", "SUB"
    ));
    out.push('\n');
    for u in &list.units {
        let active = format!("{:<active_w$}", u.active);
        let active = if u.active == "failed" {
            style.red(&active)
        } else {
            active
        };
        out.push_str(&format!(
            "{:<unit_w$}  {active}  {:<sub_w$}  {}\n",
            u.unit, u.sub, u.description
        ));
    }
    let failed = list.units.iter().filter(|u| u.active == "failed").count();
    out.push_str(&format!(
        "\n{} service(s) shown, {} failed.\n",
        list.units.len(),
        failed
    ));
    out
}

pub fn process_list(style: &Style, procs: &[Process]) -> String {
    let user_of = |p: &Process| {
        p.user
            .clone()
            .or_else(|| p.uid.map(|u| u.to_string()))
            .unwrap_or_else(|| "?".to_string())
    };
    let user_w = procs
        .iter()
        .map(|p| user_of(p).len())
        .max()
        .unwrap_or(4)
        .max(4);
    let mut out = style.blue(&format!(
        "{:>7}  {:>7}  {:<user_w$}  {:<5}  {:>10}  COMMAND",
        "PID", "PPID", "USER", "STATE", "MEMORY"
    ));
    out.push('\n');
    for p in procs {
        let mem = p.rss_bytes.map_or_else(|| "-".to_string(), format_bytes);
        out.push_str(&format!(
            "{:>7}  {:>7}  {:<user_w$}  {:<5}  {:>10}  {}\n",
            p.pid,
            p.ppid,
            user_of(p),
            p.state,
            mem,
            p.command
        ));
    }
    out.push_str(&format!("\n{} process(es).\n", procs.len()));
    out
}

pub fn security_status(style: &Style, s: &SecurityStatus) -> String {
    let mut out = String::new();
    out.push_str(&row(
        "Security modules",
        &s.lsm
            .as_ref()
            .map_or_else(|| "unavailable".to_string(), |l| l.join(", ")),
    ));
    let yn = |v: Option<bool>, yes: &str, no: &str| {
        v.map_or_else(
            || "unavailable".to_string(),
            |b| if b { yes } else { no }.to_string(),
        )
    };
    out.push_str(&row(
        "AppArmor",
        &yn(s.apparmor_enabled, "enabled", "disabled"),
    ));
    out.push_str(&row("Lockdown mode", &or_unavailable(&s.lockdown)));
    out.push_str(&row(
        "Module signatures",
        &yn(s.module_sig_enforce, "enforced", "not enforced"),
    ));
    out.push_str("\nKernel hardening\n");
    for (name, value) in &s.hardening {
        out.push_str(&format!("  {name:<36}{}\n", or_unavailable(value)));
    }
    out.push_str(&notes(style, &s.unavailable));
    out
}

pub fn doctor_report(style: &Style, report: &doctor::Report, quiet: bool) -> String {
    let mut out = String::new();
    for c in &report.checks {
        if quiet && c.level == Level::Ok {
            continue;
        }
        let word = format!("{:<8}", c.level.as_str());
        let word = match c.level {
            Level::Ok => style.green(&word),
            Level::Warning => word,
            Level::Error => style.red(&word),
        };
        out.push_str(&format!("{word} {}\n", c.message));
    }
    let (ok, warn, err) = (
        report.count(Level::Ok),
        report.count(Level::Warning),
        report.count(Level::Error),
    );
    out.push_str(&format!("\n{ok} ok, {warn} warning(s), {err} error(s).\n"));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use xlin_core::{doctor, hardware, process, security, system, user, Root};

    const PLAIN: Style = Style { on: false };

    fn fixture() -> Root {
        Root::new(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../xlin-core/tests/fixtures/xlinos-live"
        ))
    }

    #[test]
    fn byte_and_time_formatting() {
        assert_eq!(format_bytes(512 << 20), "512.0 MiB");
        assert_eq!(format_bytes(3 << 29), "1.5 GiB");
        assert_eq!(format_bytes(0), "0.0 MiB");
        assert_eq!(format_bytes(5 << 40), "5.0 TiB");
        assert_eq!(format_uptime(30), "30 s");
        assert_eq!(format_uptime(300), "5 min");
        assert_eq!(format_uptime(8040), "2 h 14 min");
        assert_eq!(format_uptime(90_061), "1 d 1 h 1 min");
    }

    #[test]
    fn system_info_text() {
        let text = system_info(&PLAIN, &system::info(&fixture()));
        assert!(text.contains(&row(
            "Operating system",
            "XlinOS live (test image, Xlin 6.18.64-xlin)"
        )));
        assert!(text.contains(&row("Kernel", "6.18.64-xlin (Xlin kernel)")));
        assert!(text.contains(&row("Host name", "xlin")));
        assert!(text.contains(&row("Uptime", "2 h 14 min")));
        assert!(!text.contains("unavailable"));
    }

    #[test]
    fn unavailable_values_are_explained() {
        let empty = Root::new(std::env::temp_dir().join("xlin-cli-no-such-root-dir"));
        let text = system_info(&PLAIN, &system::info(&empty));
        assert!(text.contains(&row("Kernel", "unavailable")));
        assert!(text.contains("Why some values are unavailable:"));
        assert!(text.contains("kernel_release: cannot read /proc/sys/kernel/osrelease"));
    }

    #[test]
    fn hardware_info_text() {
        let text = hardware_info(&PLAIN, &hardware::info(&fixture()));
        assert!(text.contains(&row("Machine", "Dell Inc. Latitude 7390")));
        assert!(text.contains("(4 logical)"));
        assert!(text.contains("7.7 GiB total, 5.7 GiB available"));
        assert!(text.contains("nvme0n1"));
        assert!(text.contains("SAMSUNG MZVLB256HAHQ-000L7"));
        assert!(text.contains("USB DISK 3.0 (removable)"));
        assert!(!text.contains("loop0"));
    }

    #[test]
    fn user_info_text() {
        let text = user_info(&user::info(&fixture(), None).unwrap());
        assert!(text.contains(&row("User", "xlin (you)")));
        assert!(text.contains(&row("Groups", "xlin, wheel, users")));
        assert!(text.contains(&row("Privilege level", "normal user")));
        assert!(text.contains(&row("SUS session", "inactive")));
        assert!(text.contains(&row("SUR session", "inactive")));
    }

    #[test]
    fn process_list_text() {
        let text = process_list(&PLAIN, &process::list(&fixture()).unwrap());
        assert!(text.contains("PID"));
        assert!(text.contains("/sbin/init"));
        assert!(text.contains("[kthreadd]"));
        assert!(text.contains("17.1 MiB"));
        assert!(text.contains("5 process(es)."));
    }

    #[test]
    fn security_text() {
        let text = security_status(&PLAIN, &security::status(&fixture()));
        assert!(text.contains(&row(
            "Security modules",
            "capability, landlock, lockdown, yama, apparmor, bpf"
        )));
        assert!(text.contains(&row("AppArmor", "enabled")));
        assert!(text.contains(&row("Lockdown mode", "none")));
        assert!(text.contains("kernel.kptr_restrict"));
    }

    #[test]
    fn doctor_text_and_quiet_mode() {
        let report = doctor::run(&fixture());
        let full = doctor_report(&PLAIN, &report, false);
        assert!(full.contains("ok       kernel is an Xlin kernel (6.18.64-xlin)"));
        assert!(full.contains("ok       6 security modules are active"));
        assert!(full.contains("warning  kernel lockdown mode is \"none\""));
        let quiet = doctor_report(&PLAIN, &report, true);
        assert!(!quiet.contains("ok       kernel"));
        assert!(quiet.contains("warning"));
        assert!(quiet.contains("error(s)."));
    }

    #[test]
    fn colour_appears_only_when_enabled() {
        let report = doctor::run(&fixture());
        assert!(!doctor_report(&PLAIN, &report, false).contains('\x1b'));
        let coloured = doctor_report(&Style { on: true }, &report, false);
        assert!(coloured.contains("\x1b[32mok      \x1b[0m"));
    }

    #[test]
    fn service_table() {
        use xlin_core::service::{parse_list_units, ServiceList};
        let units = parse_list_units(
            "a.service loaded active running Alpha\nb.service loaded failed failed Beta broke\n",
        );
        let text = service_list(
            &Style { on: true },
            &ServiceList {
                failed_only: false,
                units,
            },
        );
        assert!(text.contains("\x1b[31mfailed\x1b[0m"));
        assert!(text.contains("2 service(s) shown, 1 failed."));
        let none = service_list(
            &PLAIN,
            &ServiceList {
                failed_only: true,
                units: vec![],
            },
        );
        assert_eq!(none, "No failed services.\n");
    }
}
