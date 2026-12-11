// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `xlin user info`: the current account, or a named one. Reads `/etc/passwd`, `/etc/group` and the
//! process's own status. Never reads `/etc/shadow`.

use crate::error::{Error, Result};
use crate::json::{Json, ToJson};
use crate::root::Root;

#[derive(Debug, Clone, PartialEq)]
pub struct PasswdEntry {
    pub name: String,
    pub uid: u32,
    pub gid: u32,
    pub home: String,
    pub shell: String,
}

#[derive(Debug, Clone, PartialEq)]
pub struct GroupEntry {
    pub name: String,
    pub gid: u32,
    pub members: Vec<String>,
}

/// What kind of account this is. Whether an administrator (SUS) or root (SUR) elevation is active right
/// now is a separate fact: see `sus_remaining` and `sur_remaining`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Privilege {
    User,
    Root,
}

impl Privilege {
    pub fn as_str(&self) -> &'static str {
        match self {
            Privilege::User => "user",
            Privilege::Root => "root",
        }
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct UserInfo {
    /// True when this is the account running `xlin`, false when a name was asked for.
    pub is_current: bool,
    pub name: Option<String>,
    pub uid: u32,
    pub gid: u32,
    pub home: Option<String>,
    pub shell: Option<String>,
    /// Group names; a group without a name is shown as its number.
    pub groups: Vec<String>,
    pub privilege: Privilege,
    /// Seconds left in this account's SUS session, if one is active.
    pub sus_remaining: Option<u64>,
    /// Seconds left in this account's SUR session, if one is active.
    pub sur_remaining: Option<u64>,
}

impl UserInfo {
    /// The level to show: `user`, `sus`, `sur` or `root` (the root account itself).
    pub fn level_name(&self) -> &'static str {
        if self.privilege == Privilege::Root {
            "root"
        } else if self.sur_remaining.is_some() {
            "sur"
        } else if self.sus_remaining.is_some() {
            "sus"
        } else {
            "user"
        }
    }
}

fn sessions(root: &Root, uid: u32) -> (Option<u64>, Option<u64>) {
    let at = crate::privilege::now();
    (
        crate::privilege::session_remaining(root, uid, crate::privilege::Level::Sus, at),
        crate::privilege::session_remaining(root, uid, crate::privilege::Level::Sur, at),
    )
}

pub fn parse_passwd(text: &str) -> Vec<PasswdEntry> {
    text.lines()
        .filter_map(|line| {
            let f: Vec<&str> = line.split(':').collect();
            if f.len() < 7 || line.starts_with('#') {
                return None;
            }
            Some(PasswdEntry {
                name: f[0].to_string(),
                uid: f[2].parse().ok()?,
                gid: f[3].parse().ok()?,
                home: f[5].to_string(),
                shell: f[6].to_string(),
            })
        })
        .collect()
}

pub fn parse_group(text: &str) -> Vec<GroupEntry> {
    text.lines()
        .filter_map(|line| {
            let f: Vec<&str> = line.split(':').collect();
            if f.len() < 4 || line.starts_with('#') {
                return None;
            }
            let members = f[3]
                .split(',')
                .filter(|m| !m.is_empty())
                .map(str::to_string)
                .collect();
            Some(GroupEntry {
                name: f[0].to_string(),
                gid: f[2].parse().ok()?,
                members,
            })
        })
        .collect()
}

/// Effective uid, effective gid and supplementary groups from `/proc/self/status`.
pub fn parse_status_identity(text: &str) -> Option<(u32, u32, Vec<u32>)> {
    let mut uid = None;
    let mut gid = None;
    let mut groups = Vec::new();
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("Uid:") {
            uid = rest.split_whitespace().nth(1).and_then(|v| v.parse().ok());
        } else if let Some(rest) = line.strip_prefix("Gid:") {
            gid = rest.split_whitespace().nth(1).and_then(|v| v.parse().ok());
        } else if let Some(rest) = line.strip_prefix("Groups:") {
            groups = rest
                .split_whitespace()
                .filter_map(|v| v.parse().ok())
                .collect();
        }
    }
    Some((uid?, gid?, groups))
}

pub fn passwd(root: &Root) -> Result<Vec<PasswdEntry>> {
    Ok(parse_passwd(&root.read("/etc/passwd")?))
}

pub fn group(root: &Root) -> Result<Vec<GroupEntry>> {
    Ok(parse_group(&root.read("/etc/group")?))
}

/// `name` of `None` describes the current user.
pub fn info(root: &Root, name: Option<&str>) -> Result<UserInfo> {
    let users = passwd(root)?;
    let groups = group(root)?;
    let group_name = |gid: u32| {
        groups
            .iter()
            .find(|g| g.gid == gid)
            .map_or_else(|| gid.to_string(), |g| g.name.clone())
    };

    match name {
        Some(name) => {
            let entry = users
                .iter()
                .find(|u| u.name == name)
                .ok_or_else(|| Error::NotFound {
                    what: format!("user '{name}'"),
                })?;
            let mut names = vec![group_name(entry.gid)];
            for g in groups
                .iter()
                .filter(|g| g.members.iter().any(|m| m == name))
            {
                if !names.contains(&g.name) {
                    names.push(g.name.clone());
                }
            }
            Ok(UserInfo {
                is_current: false,
                name: Some(entry.name.clone()),
                uid: entry.uid,
                gid: entry.gid,
                home: Some(entry.home.clone()),
                shell: Some(entry.shell.clone()),
                groups: names,
                privilege: if entry.uid == 0 {
                    Privilege::Root
                } else {
                    Privilege::User
                },
                sus_remaining: sessions(root, entry.uid).0,
                sur_remaining: sessions(root, entry.uid).1,
            })
        }
        None => {
            let status = root.read("/proc/self/status")?;
            let (uid, gid, supplementary) = parse_status_identity(&status).ok_or_else(|| {
                Error::Failed(
                    "cannot read the user and group numbers from /proc/self/status".to_string(),
                )
            })?;
            let entry = users.iter().find(|u| u.uid == uid);
            let mut names = vec![group_name(gid)];
            for g in supplementary {
                let n = group_name(g);
                if !names.contains(&n) {
                    names.push(n);
                }
            }
            Ok(UserInfo {
                is_current: true,
                name: entry.map(|e| e.name.clone()),
                uid,
                gid,
                home: entry.map(|e| e.home.clone()),
                shell: entry.map(|e| e.shell.clone()),
                groups: names,
                privilege: if uid == 0 {
                    Privilege::Root
                } else {
                    Privilege::User
                },
                sus_remaining: sessions(root, uid).0,
                sur_remaining: sessions(root, uid).1,
            })
        }
    }
}

fn session_word(remaining: Option<u64>) -> &'static str {
    if remaining.is_some() {
        "active"
    } else {
        "inactive"
    }
}

impl ToJson for UserInfo {
    fn to_json(&self) -> Json {
        Json::obj(vec![
            ("schema", Json::Uint(crate::JSON_SCHEMA)),
            ("command", Json::str("user info")),
            ("current", Json::Bool(self.is_current)),
            ("name", Json::opt_str(&self.name)),
            ("uid", Json::Uint(self.uid.into())),
            ("gid", Json::Uint(self.gid.into())),
            ("home", Json::opt_str(&self.home)),
            ("shell", Json::opt_str(&self.shell)),
            (
                "groups",
                Json::Arr(self.groups.iter().map(Json::str).collect()),
            ),
            (
                "privilege",
                Json::obj(vec![
                    ("level", Json::str(self.level_name())),
                    ("sus", Json::str(session_word(self.sus_remaining))),
                    ("sur", Json::str(session_word(self.sur_remaining))),
                ]),
            ),
        ])
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutil::{fixture, TempTree};

    #[test]
    fn passwd_and_group_parsing() {
        let users =
            parse_passwd("root:x:0:0::/root:/bin/bash\n# c\nbad:line\nx:x:notanumber:1::/h:/s\n");
        assert_eq!(users.len(), 1);
        assert_eq!(
            users[0],
            PasswdEntry {
                name: "root".into(),
                uid: 0,
                gid: 0,
                home: "/root".into(),
                shell: "/bin/bash".into()
            }
        );
        let groups = parse_group("wheel:x:10:a,b\nempty:x:11:\n");
        assert_eq!(groups[0].members, ["a", "b"]);
        assert!(groups[1].members.is_empty());
    }

    #[test]
    fn identity_from_status() {
        let (uid, gid, groups) =
            parse_status_identity("Uid:\t1\t1000\t3\t4\nGid:\t5\t1001\t7\t8\nGroups:\t10 100 \n")
                .unwrap();
        assert_eq!((uid, gid), (1000, 1001), "effective ids, not real ids");
        assert_eq!(groups, [10, 100]);
        assert_eq!(parse_status_identity("Name:\tx\n"), None);
    }

    #[test]
    fn current_user_from_the_fixture() {
        let me = info(&fixture(), None).unwrap();
        assert!(me.is_current);
        assert_eq!(me.name.as_deref(), Some("xlin"));
        assert_eq!(me.uid, 1000);
        assert_eq!(me.home.as_deref(), Some("/home/xlin"));
        assert_eq!(me.groups, ["xlin", "wheel", "users"]);
        assert_eq!(me.privilege, Privilege::User);
    }

    #[test]
    fn named_user_and_root_level() {
        let root_user = info(&fixture(), Some("root")).unwrap();
        assert!(!root_user.is_current);
        assert_eq!(root_user.privilege, Privilege::Root);
        assert_eq!(root_user.groups, ["root"]);
        let xlin = info(&fixture(), Some("xlin")).unwrap();
        assert_eq!(xlin.groups, ["xlin", "wheel", "users"]);
    }

    #[test]
    fn unknown_user_is_not_found() {
        let e = info(&fixture(), Some("nobody-here")).unwrap_err();
        assert!(matches!(e, Error::NotFound { .. }));
        assert_eq!(e.exit_code(), 1);
        assert_eq!(e.to_string(), "user 'nobody-here' not found");
    }

    #[test]
    fn unknown_uid_has_no_name_but_is_still_reported() {
        let tree = TempTree::new(&[
            ("/etc/passwd", "root:x:0:0::/root:/bin/bash\n"),
            ("/etc/group", "root:x:0:\n"),
            (
                "/proc/self/status",
                "Uid:\t4000\t4000\t4000\t4000\nGid:\t4000\t4000\t4000\t4000\nGroups:\t\n",
            ),
        ]);
        let me = info(&tree.root(), None).unwrap();
        assert_eq!(me.name, None);
        assert_eq!(me.uid, 4000);
        assert_eq!(me.groups, ["4000"]);
    }

    #[test]
    fn missing_passwd_is_an_error() {
        let tree = TempTree::new(&[]);
        assert!(info(&tree.root(), None).is_err());
    }

    #[test]
    fn json_reports_sessions_as_inactive_without_a_session_file() {
        let text = info(&fixture(), None).unwrap().to_json().render();
        assert!(text.contains("\"level\": \"user\""));
        assert!(text.contains("\"sus\": \"inactive\""));
        assert!(text.contains("\"sur\": \"inactive\""));
    }
}
