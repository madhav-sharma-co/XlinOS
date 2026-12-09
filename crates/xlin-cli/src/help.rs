// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin help`: the short command summary. The manual (`xlin` with no arguments) has the full story.

use crate::style::Style;

/// One `xlin` command as shown in help. This table is the list of commands that exist; a test checks
/// that the manual documents every one of them.
pub struct CommandDoc {
    pub name: &'static str,
    pub usage: &'static str,
    pub summary: &'static str,
}

pub const COMMANDS: [CommandDoc; 9] = [
    CommandDoc {
        name: "system info",
        usage: "xlin system info",
        summary: "XlinOS version, kernel, host name and uptime",
    },
    CommandDoc {
        name: "hardware info",
        usage: "xlin hardware info",
        summary: "processor, memory, machine model and disks",
    },
    CommandDoc {
        name: "user info",
        usage: "xlin user info [NAME]",
        summary: "you (or the named account): numbers, home, groups, privilege level",
    },
    CommandDoc {
        name: "service list",
        usage: "xlin service list [--failed]",
        summary: "systemd services and whether they are running",
    },
    CommandDoc {
        name: "process list",
        usage: "xlin process list",
        summary: "running processes",
    },
    CommandDoc {
        name: "security status",
        usage: "xlin security status",
        summary: "active security modules and kernel hardening",
    },
    CommandDoc {
        name: "doctor",
        usage: "xlin doctor",
        summary: "check the system and explain any problem",
    },
    CommandDoc {
        name: "help",
        usage: "xlin help [TOPIC]",
        summary: "this summary; 'xlin help manual' shows the full manual",
    },
    CommandDoc {
        name: "--version",
        usage: "xlin --version",
        summary: "the version of xlin",
    },
];

pub const AREAS: [&str; 6] = [
    "system", "hardware", "user", "service", "process", "security",
];

pub fn version_line() -> String {
    format!(
        "xlin {} (xlin-core {})",
        env!("CARGO_PKG_VERSION"),
        xlin_core::VERSION
    )
}

const OPTIONS: &str = "\
Options (they work with every command):
  --json            print one JSON document instead of text
  --color WHEN      auto (default), always or never
  --quiet           with 'xlin doctor': show only warnings and errors
  --root DIR        read system files from DIR instead of / (for tests and rescue use)
  --help, -h        show help
  --version         show the version";

const EXIT_CODES: &str = "\
Exit codes:
  0  success
  1  the command ran but failed (for 'xlin doctor': a check found an error)
  2  the command was typed wrongly
  3  permission denied
  4  this system cannot provide that information (for example systemd is not running)";

pub fn general(style: &Style) -> String {
    let mut out = String::new();
    out.push_str(&format!(
        "{} - XlinOS system management\n\n",
        version_line()
    ));
    out.push_str("Usage: xlin [OPTIONS] [COMMAND]\n\n");
    out.push_str("Run 'xlin' with no arguments to read the complete XlinOS manual.\n\n");
    out.push_str("Commands:\n");
    for c in COMMANDS.iter() {
        out.push_str(&format!(
            "  {}  {}\n",
            style.blue(&format!("{:<30}", c.usage)),
            c.summary
        ));
    }
    out.push('\n');
    out.push_str(OPTIONS);
    out.push_str("\n\n");
    out.push_str(EXIT_CODES);
    out.push_str("\n\nPackages are managed by xpm, not by xlin. Try: xpm --help\n");
    out
}

/// Help for `xlin help TOPIC`. `None` when the topic is not known.
pub fn topic(style: &Style, topic: &str) -> Option<String> {
    let words: Vec<&str> = topic.split_whitespace().collect();
    let exact = |name: &str| COMMANDS.iter().find(|c| c.name == name);

    let matching: Vec<&CommandDoc> = match words.as_slice() {
        [area] if AREAS.contains(area) => COMMANDS
            .iter()
            .filter(|c| c.name.starts_with(&format!("{area} ")))
            .collect(),
        [one] => exact(one).into_iter().collect(),
        [area, verb] => exact(&format!("{area} {verb}")).into_iter().collect(),
        _ => Vec::new(),
    };
    if matching.is_empty() {
        return None;
    }
    let mut out = String::new();
    for c in matching {
        out.push_str(&format!("{}\n  {}\n\n", style.blue(c.usage), c.summary));
    }
    out.push_str(
        "Add --json for machine-readable output. 'xlin' with no arguments shows the full manual.\n",
    );
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    const PLAIN: Style = Style { on: false };

    #[test]
    fn general_help_lists_every_command_and_the_xpm_pointer() {
        let text = general(&PLAIN);
        for c in COMMANDS.iter() {
            assert!(text.contains(c.usage), "{} missing", c.usage);
        }
        assert!(text.contains("xpm --help"));
        assert!(text.contains("Exit codes:"));
        assert!(!text.contains('\x1b'));
    }

    #[test]
    fn topics() {
        let area = topic(&PLAIN, "system").unwrap();
        assert!(area.contains("xlin system info"));
        assert!(!area.contains("xlin doctor"));
        assert!(topic(&PLAIN, "doctor").unwrap().contains("xlin doctor"));
        assert!(topic(&PLAIN, "service list").unwrap().contains("--failed"));
        assert!(topic(&PLAIN, "nonsense").is_none());
        assert!(topic(&PLAIN, "system nonsense").is_none());
        assert!(topic(&PLAIN, "install").is_none(), "no package topics");
    }

    #[test]
    fn colour_is_applied_only_when_on() {
        assert!(general(&Style { on: true }).contains("\x1b[34m"));
    }
}
