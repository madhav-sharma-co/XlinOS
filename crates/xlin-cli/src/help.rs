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

pub const COMMANDS: [CommandDoc; 22] = [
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
        name: "prompt",
        usage: "xlin prompt",
        summary: "the symbol for your shell prompt: ❯ user, ◆ SUS, ! SUR",
    },
    CommandDoc {
        name: "sus|sur login",
        usage: "xlin sus|sur login [--password-stdin]",
        summary: "start a 15-minute administrator (SUS) or root (SUR) session",
    },
    CommandDoc {
        name: "sus|sur logout",
        usage: "xlin sus|sur logout",
        summary: "end the SUS or SUR session now",
    },
    CommandDoc {
        name: "sus|sur status",
        usage: "xlin sus|sur status",
        summary: "show whether a SUS or SUR session is active",
    },
    CommandDoc {
        name: "service start|stop|restart",
        usage: "xlin service start|stop|restart NAME",
        summary: "start, stop or restart a service (needs SUS)",
    },
    CommandDoc {
        name: "log show",
        usage: "xlin log show [SERVICE]",
        summary: "the last 200 lines of the system log (needs SUS)",
    },
    CommandDoc {
        name: "user create|lock",
        usage: "xlin user create|lock NAME",
        summary: "create a regular account, or lock one (needs SUS)",
    },
    CommandDoc {
        name: "user delete",
        usage: "xlin user delete NAME",
        summary: "delete a regular account and its home folder (needs SUR)",
    },
    CommandDoc {
        name: "hostname set",
        usage: "xlin hostname set NAME",
        summary: "change the name of this computer (needs SUS)",
    },
    CommandDoc {
        name: "system reboot",
        usage: "xlin system reboot",
        summary: "restart the computer (needs SUR)",
    },
    CommandDoc {
        name: "system shutdown",
        usage: "xlin system shutdown",
        summary: "turn the computer off (needs SUR)",
    },
    CommandDoc {
        name: "file edit",
        usage: "xlin file edit FILE",
        summary: "edit a system file in your editor (needs SUR)",
    },
    CommandDoc {
        name: "file replace",
        usage: "xlin file replace FILE SOURCE",
        summary: "replace a system file with another file (needs SUR)",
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

pub const AREAS: [&str; 11] = [
    "system", "hardware", "user", "service", "process", "security", "sus", "sur", "log",
    "hostname", "file",
];

/// Does the command named `name` (for example `sus|sur login`) answer to `area` and `verb`?
fn answers_to(name: &str, area: &str, verb: Option<&str>) -> bool {
    match name.split_once(' ') {
        Some((areas, verbs)) => {
            areas.split('|').any(|a| a == area)
                && verb.is_none_or(|v| verbs.split('|').any(|x| x == v))
        }
        None => verb.is_none() && name == area,
    }
}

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
    let find = |area: &str, verb: Option<&str>| -> Vec<&CommandDoc> {
        COMMANDS
            .iter()
            .filter(|c| answers_to(c.name, area, verb))
            .collect()
    };

    let matching: Vec<&CommandDoc> = match words.as_slice() {
        [area] if AREAS.contains(area) => find(area, None),
        [one] => COMMANDS.iter().filter(|c| c.name == *one).collect(),
        [area, verb] => find(area, Some(verb)),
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
        assert!(topic(&PLAIN, "sus").unwrap().contains("xlin sus|sur login"));
        assert!(topic(&PLAIN, "sur login")
            .unwrap()
            .contains("--password-stdin"));
        assert!(topic(&PLAIN, "service restart")
            .unwrap()
            .contains("restart NAME"));
        assert!(topic(&PLAIN, "prompt").unwrap().contains("xlin prompt"));
        assert!(topic(&PLAIN, "user delete").unwrap().contains("SUR"));
    }

    #[test]
    fn colour_is_applied_only_when_on() {
        assert!(general(&Style { on: true }).contains("\x1b[34m"));
    }
}
