// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Integration tests: run the real `xlin` executable.
//!
//! Most tests read the checked-in fixture tree with `--root`, so the results do not depend on the
//! machine. Tests marked "host" run against the real system they execute on.

mod json;

use json::{check, parse, schema_for, J};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

const FIXTURE: &str = concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/../xlin-core/tests/fixtures/xlinos-live"
);
const MANUAL: &str = include_str!("../src/manual.txt");
const JSON_COMMANDS: [&str; 10] = [
    "system info",
    "hardware info",
    "user info",
    "service list",
    "process list",
    "security status",
    "doctor",
    "prompt",
    "sus status",
    "sur status",
];

struct Out {
    stdout: String,
    stderr: String,
    code: i32,
}

fn xlin_env(args: &[&str], env: &[(&str, &str)]) -> Out {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_xlin"));
    cmd.args(args)
        .env_remove("NO_COLOR")
        .env_remove("PAGER")
        .env_remove("LC_ALL")
        .env_remove("LC_CTYPE")
        .env("LANG", "C.UTF-8")
        .env("TERM", "xterm");
    for (k, v) in env {
        cmd.env(k, v);
    }
    let out = cmd.output().expect("run xlin");
    Out {
        stdout: String::from_utf8_lossy(&out.stdout).into_owned(),
        stderr: String::from_utf8_lossy(&out.stderr).into_owned(),
        code: out.status.code().unwrap_or(-1),
    }
}

fn xlin(args: &[&str]) -> Out {
    xlin_env(args, &[])
}

fn on_fixture(args: &[&str]) -> Out {
    let mut all = vec!["--root", FIXTURE];
    all.extend_from_slice(args);
    xlin(&all)
}

fn effective_uid() -> u32 {
    let status = fs::read_to_string("/proc/self/status").expect("read /proc/self/status");
    let line = status
        .lines()
        .find(|l| l.starts_with("Uid:"))
        .expect("Uid line");
    line.split_whitespace()
        .nth(2)
        .expect("effective uid")
        .parse()
        .expect("number")
}

fn assert_valid(command: &str, json_text: &str) -> J {
    let value =
        parse(json_text).unwrap_or_else(|e| panic!("{command}: invalid JSON ({e}):\n{json_text}"));
    let (ty, name) = schema_for(command);
    check(&ty, &value, "$").unwrap_or_else(|e| panic!("{command}: {e}\n{json_text}"));
    let J::Obj(fields) = &value else {
        unreachable!()
    };
    assert!(
        fields.contains(&("schema".to_string(), J::Num(1))),
        "{command}: schema must be 1"
    );
    assert!(
        fields.contains(&("command".to_string(), J::Str(name.to_string()))),
        "{command}: wrong command field"
    );
    value
}

// ---------------------------------------------------------------- the manual

#[test]
fn xlin_with_no_arguments_shows_the_complete_manual() {
    let out = xlin(&[]);
    assert_eq!(out.code, 0);
    assert_eq!(out.stdout, MANUAL);
    assert_eq!(out.stderr, "");
    for section in [
        "1. WELCOME",
        "2. YOUR PROMPT AND PRIVILEGE LEVELS",
        "4. THE XLIN COMMANDS",
        "5. INSTALLING AND REMOVING SOFTWARE (XPM)",
        "6. WHEN SOMETHING GOES WRONG",
    ] {
        assert!(out.stdout.contains(section), "manual lacks {section}");
    }
}

#[test]
fn help_manual_is_the_same_manual() {
    let out = xlin(&["help", "manual"]);
    assert_eq!((out.code, out.stdout.as_str()), (0, MANUAL));
}

#[test]
fn manual_is_plain_text_when_not_a_terminal_even_if_colour_is_forced() {
    assert!(!xlin(&["--color", "always"]).stdout.contains('\x1b'));
}

// ---------------------------------------------------------------- help and version

#[test]
fn version() {
    let out = xlin(&["--version"]);
    assert_eq!(out.code, 0);
    assert_eq!(out.stdout, "xlin 0.1.0 (xlin-core 0.1.0)\n");
}

#[test]
fn help_lists_commands_and_points_to_xpm() {
    let out = xlin(&["help"]);
    assert_eq!(out.code, 0);
    for c in [
        "xlin system info",
        "xlin hardware info",
        "xlin user info",
        "xlin service list",
        "xlin process list",
        "xlin security status",
        "xlin doctor",
        "xlin help",
        "xlin --version",
    ] {
        assert!(out.stdout.contains(c), "help lacks {c}");
    }
    assert!(out.stdout.contains("xpm --help"));
    assert!(!out.stdout.contains("xlin install"));
    assert_eq!(xlin(&["--help"]).stdout, out.stdout);
}

#[test]
fn help_topics() {
    let out = xlin(&["help", "system"]);
    assert_eq!(out.code, 0);
    assert!(out.stdout.contains("xlin system info"));
    assert_eq!(xlin(&["doctor", "--help"]).code, 0);
    let bad = xlin(&["help", "bogus"]);
    assert_eq!(bad.code, 2);
    assert!(bad.stderr.contains("no help for 'bogus'"));
}

// ---------------------------------------------------------------- commands on the fixture

#[test]
fn every_command_prints_text_and_valid_json_on_the_fixture() {
    for command in JSON_COMMANDS {
        let words: Vec<&str> = command.split(' ').collect();
        if command == "service list" {
            continue; // needs the running system; covered by the host tests
        }
        let text = on_fixture(&words);
        assert_eq!(text.code, 0, "{command}: {}", text.stderr);
        assert!(!text.stdout.trim().is_empty(), "{command}: empty output");
        assert_eq!(text.stderr, "", "{command}: wrote to stderr");
        assert!(
            !text.stdout.contains('\x1b'),
            "{command}: colour in piped output"
        );

        let mut json_args = words.clone();
        json_args.push("--json");
        let json = on_fixture(&json_args);
        assert_eq!(json.code, 0, "{command} --json: {}", json.stderr);
        assert_eq!(json.stderr, "");
        assert!(
            json.stdout.ends_with('\n') && !json.stdout.ends_with("\n\n"),
            "{command}: JSON must end with exactly one newline"
        );
        assert_valid(command, &json.stdout);
    }
}

#[test]
fn fixture_values_come_through_in_json() {
    let J::Obj(sys) = assert_valid(
        "system info",
        &on_fixture(&["system", "info", "--json"]).stdout,
    ) else {
        panic!()
    };
    let get =
        |fields: &Vec<(String, J)>, k: &str| fields.iter().find(|(n, _)| n == k).unwrap().1.clone();
    assert_eq!(get(&sys, "hostname"), J::Str("xlin".into()));
    assert_eq!(get(&sys, "uptime_seconds"), J::Num(8040));
    let J::Obj(kernel) = get(&sys, "kernel") else {
        panic!()
    };
    assert_eq!(get(&kernel, "release"), J::Str("6.18.64-xlin".into()));
    assert_eq!(get(&kernel, "is_xlin"), J::Bool(true));

    let J::Obj(user) = assert_valid("user info", &on_fixture(&["user", "info", "--json"]).stdout)
    else {
        panic!()
    };
    assert_eq!(get(&user, "name"), J::Str("xlin".into()));
    let J::Obj(privilege) = get(&user, "privilege") else {
        panic!()
    };
    assert_eq!(get(&privilege, "level"), J::Str("user".into()));
    assert_eq!(get(&privilege, "sus"), J::Str("inactive".into()));
    assert_eq!(get(&privilege, "sur"), J::Str("inactive".into()));

    let J::Obj(procs) = assert_valid(
        "process list",
        &on_fixture(&["process", "list", "--json"]).stdout,
    ) else {
        panic!()
    };
    assert_eq!(get(&procs, "count"), J::Num(5));
}

#[test]
fn doctor_exit_code_follows_errors_not_warnings() {
    let fixture = on_fixture(&["doctor"]);
    assert_eq!(fixture.code, 0, "warnings only: {}", fixture.stdout);
    assert!(fixture.stdout.contains("warning"));

    let empty = std::env::temp_dir().join(format!("xlin-empty-root-{}", std::process::id()));
    fs::create_dir_all(&empty).unwrap();
    let out = xlin(&["--root", empty.to_str().unwrap(), "doctor"]);
    fs::remove_dir_all(&empty).unwrap();
    assert_eq!(out.code, 1, "an empty system has errors");
    assert!(out.stdout.contains("error"));
    let quiet = on_fixture(&["doctor", "--quiet"]);
    assert!(
        !quiet.stdout.lines().any(|l| l.starts_with("ok ")),
        "--quiet hides ok lines:\n{}",
        quiet.stdout
    );
}

#[test]
fn unreadable_values_are_reported_not_invented() {
    let missing = std::env::temp_dir().join(format!("xlin-missing-root-{}", std::process::id()));
    let out = xlin(&[
        "--root",
        missing.to_str().unwrap(),
        "system",
        "info",
        "--json",
    ]);
    assert_eq!(out.code, 0);
    let J::Obj(fields) = assert_valid("system info", &out.stdout) else {
        panic!()
    };
    let J::Obj(unavailable) = &fields.iter().find(|(k, _)| k == "unavailable").unwrap().1 else {
        panic!()
    };
    assert!(unavailable.iter().any(|(k, _)| k == "kernel_release"));
    assert!(fields.contains(&("hostname".to_string(), J::Null)));
}

// ---------------------------------------------------------------- colour

#[test]
fn colour_rules() {
    let piped = on_fixture(&["doctor"]);
    assert!(
        !piped.stdout.contains('\x1b'),
        "no colour when not a terminal"
    );
    assert!(!on_fixture(&["--color", "never", "doctor"])
        .stdout
        .contains('\x1b'));
    let forced = on_fixture(&["--color", "always", "doctor"]);
    assert!(forced.stdout.contains("\x1b[32m"), "ok lines are green");
    assert!(forced.stdout.contains("warning"), "words are still printed");
    let forced_despite_no_color = xlin_env(
        &["--root", FIXTURE, "--color=always", "doctor"],
        &[("NO_COLOR", "1")],
    );
    assert!(
        forced_despite_no_color.stdout.contains("\x1b[32m"),
        "an explicit --color always wins"
    );
    let json = on_fixture(&["--color", "always", "system", "info", "--json"]);
    assert!(!json.stdout.contains('\x1b'), "JSON never contains colour");
}

// ---------------------------------------------------------------- errors and exit codes

#[test]
fn package_commands_do_not_exist_and_point_to_xpm() {
    for args in [
        vec!["install", "firefox"],
        vec!["remove", "firefox"],
        vec!["search", "x"],
        vec!["update"],
        vec!["upgrade"],
        vec!["pkg", "list"],
        vec!["repo", "list"],
    ] {
        let out = xlin(&args);
        assert_eq!(out.code, 2, "{args:?}");
        assert_eq!(out.stdout, "", "{args:?}");
        assert!(
            out.stderr
                .contains("Packages are managed by xpm. Try: xpm --help"),
            "{args:?}: {}",
            out.stderr
        );
    }
}

#[test]
fn usage_errors_exit_2_with_a_hint() {
    for args in [
        vec!["frobnicate"],
        vec!["system"],
        vec!["system", "nope"],
        vec!["system", "info", "extra"],
        vec!["--json"],
        vec!["--color", "purple"],
        vec!["--nope"],
        vec!["diagnose"],
        vec!["system", "show"],
    ] {
        let out = xlin(&args);
        assert_eq!(out.code, 2, "{args:?}");
        assert_eq!(out.stdout, "", "{args:?}");
        assert!(out.stderr.starts_with("xlin: "), "{args:?}: {}", out.stderr);
        assert!(
            out.stderr.contains("Try: xlin help"),
            "{args:?}: {}",
            out.stderr
        );
    }
}

#[test]
fn unknown_user_exits_1() {
    let out = on_fixture(&["user", "info", "no-such-user"]);
    assert_eq!(out.code, 1);
    assert!(
        out.stderr.contains("user 'no-such-user' not found"),
        "{}",
        out.stderr
    );
}

#[test]
fn services_on_a_fixture_exit_4() {
    let out = on_fixture(&["service", "list"]);
    assert_eq!(out.code, 4);
    assert_eq!(out.stdout, "");
    assert!(
        out.stderr.contains("cannot be read with --root"),
        "{}",
        out.stderr
    );
}

#[test]
fn permission_denied_exits_3() {
    use std::os::unix::fs::PermissionsExt;
    if effective_uid() == 0 {
        // root can read any file, so the condition cannot be created
        eprintln!("SKIPPED permission_denied_exits_3: running as root");
        return;
    }
    let dir = std::env::temp_dir().join(format!("xlin-perm-root-{}", std::process::id()));
    fs::create_dir_all(dir.join("etc")).unwrap();
    fs::write(dir.join("etc/passwd"), "root:x:0:0::/root:/bin/sh\n").unwrap();
    fs::write(dir.join("etc/group"), "root:x:0:\n").unwrap();
    fs::set_permissions(dir.join("etc/passwd"), fs::Permissions::from_mode(0o000)).unwrap();
    let out = xlin(&["--root", dir.to_str().unwrap(), "user", "info", "root"]);
    fs::set_permissions(dir.join("etc/passwd"), fs::Permissions::from_mode(0o644)).unwrap();
    fs::remove_dir_all(&dir).unwrap();
    assert_eq!(out.code, 3, "{}", out.stderr);
    assert!(
        out.stderr.contains("permission denied reading /etc/passwd"),
        "{}",
        out.stderr
    );
}

#[test]
fn a_closed_pipe_is_not_an_error() {
    let mut child = Command::new(env!("CARGO_BIN_EXE_xlin"))
        .args(["--root", FIXTURE, "process", "list"])
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    drop(child.stdout.take());
    assert!(child.wait().unwrap().success());
}

// ---------------------------------------------------------------- read-only and privilege

fn snapshot(dir: &Path, out: &mut Vec<(PathBuf, Vec<u8>, std::time::SystemTime)>) {
    let mut entries: Vec<_> = fs::read_dir(dir)
        .unwrap()
        .map(|e| e.unwrap().path())
        .collect();
    entries.sort();
    for path in entries {
        if path.is_dir() {
            snapshot(&path, out);
        } else {
            let modified = fs::metadata(&path).unwrap().modified().unwrap();
            out.push((path.clone(), fs::read(&path).unwrap(), modified));
        }
    }
}

#[test]
fn no_command_writes_anything() {
    let mut before = Vec::new();
    snapshot(Path::new(FIXTURE), &mut before);
    for args in [
        vec!["system", "info"],
        vec!["hardware", "info"],
        vec!["user", "info"],
        vec!["process", "list"],
        vec!["security", "status"],
        vec!["doctor"],
        vec!["system", "info", "--json"],
    ] {
        let mut all = vec!["--root", FIXTURE];
        all.extend(args);
        assert_eq!(xlin(&all).code, 0);
    }
    let mut after = Vec::new();
    snapshot(Path::new(FIXTURE), &mut after);
    assert!(before == after, "a command changed the files it reads");
}

#[test]
fn runs_without_privilege_and_reports_the_real_level() {
    if std::env::var("XLIN_REQUIRE_UNPRIVILEGED").as_deref() == Ok("1") {
        assert_ne!(
            effective_uid(),
            0,
            "CI must run these tests as an ordinary user"
        );
    }
    // host: the privilege level reported is the one the process really has
    let J::Obj(user) = assert_valid("user info", &xlin(&["user", "info", "--json"]).stdout) else {
        panic!()
    };
    let J::Obj(privilege) = &user.iter().find(|(k, _)| k == "privilege").unwrap().1 else {
        panic!()
    };
    let expected = if effective_uid() == 0 { "root" } else { "user" };
    assert!(privilege.contains(&("level".to_string(), J::Str(expected.into()))));
    assert!(user.contains(&("uid".to_string(), J::Num(effective_uid().into()))));
}

// ---------------------------------------------------------------- host: the real system

#[test]
fn host_every_command_works_on_the_real_system() {
    let systemd = Path::new("/run/systemd/system").exists();
    for command in JSON_COMMANDS {
        let words: Vec<&str> = command.split(' ').collect();
        let mut json_args = words.clone();
        json_args.push("--json");
        let json = xlin(&json_args);
        let text = xlin(&words);
        if command == "service list" && !systemd {
            assert_eq!((json.code, text.code), (4, 4), "no systemd: exit 4");
            continue;
        }
        let allowed: &[i32] = if command == "doctor" { &[0, 1] } else { &[0] };
        assert!(
            allowed.contains(&json.code),
            "{command} --json exited {}: {}",
            json.code,
            json.stderr
        );
        assert!(
            allowed.contains(&text.code),
            "{command} exited {}: {}",
            text.code,
            text.stderr
        );
        assert_valid(command, &json.stdout);
        assert!(!text.stdout.trim().is_empty());
    }
}

#[test]
fn host_process_list_contains_this_test_process() {
    let J::Obj(fields) = assert_valid("process list", &xlin(&["process", "list", "--json"]).stdout)
    else {
        panic!()
    };
    let J::Arr(procs) = &fields.iter().find(|(k, _)| k == "processes").unwrap().1 else {
        panic!()
    };
    let me = u64::from(std::process::id());
    let found = procs
        .iter()
        .any(|p| matches!(p, J::Obj(f) if f.contains(&("pid".to_string(), J::Num(me)))));
    assert!(found, "pid {me} not listed");
}

#[test]
fn host_system_info_matches_the_kernel() {
    let J::Obj(fields) = assert_valid("system info", &xlin(&["system", "info", "--json"]).stdout)
    else {
        panic!()
    };
    let J::Obj(kernel) = &fields.iter().find(|(k, _)| k == "kernel").unwrap().1 else {
        panic!()
    };
    let release = fs::read_to_string("/proc/sys/kernel/osrelease")
        .unwrap()
        .trim()
        .to_string();
    assert!(kernel.contains(&("release".to_string(), J::Str(release.clone()))));
    assert!(kernel.contains(&("is_xlin".to_string(), J::Bool(release.ends_with("-xlin")))));
}

// ---------------------------------------------------------------- SUS and SUR (Stage 3)

#[test]
fn prompt_is_the_user_symbol_without_a_session() {
    let out = on_fixture(&["prompt"]);
    assert_eq!((out.code, out.stdout.as_str()), (0, "❯\n"));
    let J::Obj(fields) = assert_valid("prompt", &on_fixture(&["prompt", "--json"]).stdout) else {
        panic!()
    };
    assert!(fields.contains(&("level".to_string(), J::Str("user".into()))));
}

#[test]
fn prompt_falls_back_to_plain_symbols_when_the_terminal_or_locale_needs_it() {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_xlin"));
    let out = cmd
        .args(["--root", FIXTURE, "prompt"])
        .env("TERM", "dumb")
        .env("LANG", "C.UTF-8")
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout), ">\n");
    let out = xlin_env(
        &["--root", FIXTURE, "prompt"],
        &[("LANG", "C"), ("LC_ALL", "C")],
    );
    assert_eq!(out.stdout, ">\n");
    // the Linux text console has no glyph for the symbol
    let out = xlin_env(
        &["--root", FIXTURE, "prompt"],
        &[("TERM", "linux"), ("LANG", "C.UTF-8")],
    );
    assert_eq!(out.stdout, ">\n");
}

#[test]
fn the_prompt_cannot_be_changed_with_the_environment() {
    for (k, v) in [
        ("XLIN_PRIVILEGE", "sur"),
        ("XLIN_LEVEL", "sus"),
        ("PS1", "!"),
        ("SUDO_USER", "root"),
        ("USER", "root"),
    ] {
        let out = xlin_env(&["--root", FIXTURE, "prompt"], &[(k, v)]);
        assert_eq!(out.stdout, "❯\n", "{k}={v}");
    }
}

#[test]
fn host_prompt_matches_the_real_identity() {
    let expected = if effective_uid() == 0 { "!\n" } else { "❯\n" };
    assert_eq!(xlin(&["prompt"]).stdout, expected);
}

#[test]
fn session_status_is_inactive_on_the_fixture() {
    for level in ["sus", "sur"] {
        let out = on_fixture(&[level, "status"]);
        assert_eq!(out.code, 0);
        assert!(out.stdout.contains("inactive"), "{}", out.stdout);
    }
}

#[test]
fn login_and_privileged_commands_need_the_real_system() {
    for args in [
        vec!["sus", "login", "--password-stdin"],
        vec!["sur", "logout"],
        vec!["service", "restart", "cron"],
        vec!["log", "show"],
        vec!["user", "create", "guest"],
        vec!["system", "reboot"],
        vec!["system", "shutdown"],
    ] {
        let mut all = vec!["--root", FIXTURE];
        all.extend(&args);
        let out = xlin(&all);
        assert_eq!(out.code, 4, "{args:?}: {}", out.stderr);
        assert!(out.stderr.contains("--root"), "{args:?}: {}", out.stderr);
    }
}

#[test]
fn without_the_helper_privileged_commands_say_so() {
    if Path::new("/run/xlin/privd.sock").exists() {
        eprintln!("SKIPPED: the helper is running on this machine");
        return;
    }
    let out = xlin(&["service", "restart", "cron"]);
    assert_eq!(out.code, 4, "{}", out.stderr);
    assert!(
        out.stderr.contains("privileged helper is not running"),
        "{}",
        out.stderr
    );
}

#[test]
fn bad_privileged_commands_are_usage_errors() {
    for args in [
        vec!["sus"],
        vec!["sus", "nope"],
        vec!["sus", "login", "extra"],
        vec!["sus", "login", "--password", "hunter2"],
        vec!["service", "restart"],
        vec!["service", "restart", "a;b"],
        vec!["service", "restart", "a", "b"],
        vec!["service", "start", "-x"],
        vec!["user", "create", "root"],
        vec!["user", "create", "Bad Name"],
        vec!["user", "create", "sus-bob"],
        vec!["hostname", "set", "Bad_Name"],
        vec!["hostname", "set"],
        vec!["log", "show", "a b"],
        vec!["log", "show", "a", "b"],
        vec!["log", "tail"],
        vec!["system", "reboot", "now"],
        vec!["system", "shutdown", "now"],
        vec!["prompt", "extra"],
        vec!["service", "list", "--password-stdin"],
    ] {
        let out = xlin(&args);
        assert_eq!(out.code, 2, "{args:?}: {}", out.stderr);
        assert_eq!(out.stdout, "", "{args:?}");
    }
}

#[test]
fn passwords_are_never_accepted_as_arguments() {
    let out = xlin(&["sus", "login", "--password", "hunter2"]);
    assert_eq!(out.code, 2);
    assert!(!out.stderr.contains("hunter2") || out.stderr.contains("unknown option"));
}
