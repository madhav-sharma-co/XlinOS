// SPDX-FileCopyrightText: 2026 Axion Co.
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A small, independent JSON parser and schema checker for the tests. It is separate from the writer
//! in `xlin-core` on purpose, so the output is judged by code that did not produce it. Only what
//! `xlin` may emit is accepted: no floats and no negative numbers.

#[derive(Debug, Clone, PartialEq)]
pub enum J {
    Null,
    Bool(bool),
    Num(u64),
    Str(String),
    Arr(Vec<J>),
    Obj(Vec<(String, J)>),
}

struct Parser<'a> {
    s: &'a [u8],
    i: usize,
}

pub fn parse(text: &str) -> Result<J, String> {
    let mut p = Parser {
        s: text.as_bytes(),
        i: 0,
    };
    let value = p.value()?;
    p.ws();
    if p.i != p.s.len() {
        return Err(format!("trailing data at byte {}", p.i));
    }
    Ok(value)
}

impl Parser<'_> {
    fn ws(&mut self) {
        while self.i < self.s.len() && matches!(self.s[self.i], b' ' | b'\n' | b'\r' | b'\t') {
            self.i += 1;
        }
    }

    fn eat(&mut self, c: u8) -> Result<(), String> {
        if self.s.get(self.i) == Some(&c) {
            self.i += 1;
            Ok(())
        } else {
            Err(format!("expected '{}' at byte {}", c as char, self.i))
        }
    }

    fn word(&mut self, w: &str, v: J) -> Result<J, String> {
        if self.s[self.i..].starts_with(w.as_bytes()) {
            self.i += w.len();
            Ok(v)
        } else {
            Err(format!("bad literal at byte {}", self.i))
        }
    }

    fn value(&mut self) -> Result<J, String> {
        self.ws();
        match self.s.get(self.i) {
            None => Err("unexpected end".to_string()),
            Some(b'n') => self.word("null", J::Null),
            Some(b't') => self.word("true", J::Bool(true)),
            Some(b'f') => self.word("false", J::Bool(false)),
            Some(b'"') => Ok(J::Str(self.string()?)),
            Some(b'[') => {
                self.i += 1;
                let mut items = Vec::new();
                self.ws();
                if self.s.get(self.i) == Some(&b']') {
                    self.i += 1;
                    return Ok(J::Arr(items));
                }
                loop {
                    items.push(self.value()?);
                    self.ws();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b']') => {
                            self.i += 1;
                            return Ok(J::Arr(items));
                        }
                        _ => return Err(format!("expected ',' or ']' at byte {}", self.i)),
                    }
                }
            }
            Some(b'{') => {
                self.i += 1;
                let mut fields: Vec<(String, J)> = Vec::new();
                self.ws();
                if self.s.get(self.i) == Some(&b'}') {
                    self.i += 1;
                    return Ok(J::Obj(fields));
                }
                loop {
                    self.ws();
                    let key = self.string()?;
                    if fields.iter().any(|(k, _)| *k == key) {
                        return Err(format!("duplicate key '{key}'"));
                    }
                    self.ws();
                    self.eat(b':')?;
                    fields.push((key, self.value()?));
                    self.ws();
                    match self.s.get(self.i) {
                        Some(b',') => self.i += 1,
                        Some(b'}') => {
                            self.i += 1;
                            return Ok(J::Obj(fields));
                        }
                        _ => return Err(format!("expected ',' or '}}' at byte {}", self.i)),
                    }
                }
            }
            Some(c) if c.is_ascii_digit() => {
                let start = self.i;
                while self.i < self.s.len() && self.s[self.i].is_ascii_digit() {
                    self.i += 1;
                }
                if matches!(self.s.get(self.i), Some(b'.' | b'e' | b'E')) {
                    return Err("floats are not part of the xlin JSON format".to_string());
                }
                let text = std::str::from_utf8(&self.s[start..self.i]).unwrap();
                if text.len() > 1 && text.starts_with('0') {
                    return Err("leading zero".to_string());
                }
                text.parse()
                    .map(J::Num)
                    .map_err(|e| format!("bad number: {e}"))
            }
            Some(b'-') => Err("negative numbers are not part of the xlin JSON format".to_string()),
            Some(c) => Err(format!("unexpected '{}' at byte {}", *c as char, self.i)),
        }
    }

    fn string(&mut self) -> Result<String, String> {
        self.eat(b'"')?;
        let mut out = Vec::new();
        loop {
            let c = *self.s.get(self.i).ok_or("unterminated string")?;
            self.i += 1;
            match c {
                b'"' => {
                    return String::from_utf8(out)
                        .map_err(|_| "invalid UTF-8 in string".to_string())
                }
                b'\\' => {
                    let e = *self.s.get(self.i).ok_or("unterminated escape")?;
                    self.i += 1;
                    match e {
                        b'"' => out.push(b'"'),
                        b'\\' => out.push(b'\\'),
                        b'/' => out.push(b'/'),
                        b'n' => out.push(b'\n'),
                        b'r' => out.push(b'\r'),
                        b't' => out.push(b'\t'),
                        b'b' => out.push(8),
                        b'f' => out.push(12),
                        b'u' => {
                            let hex = std::str::from_utf8(
                                self.s.get(self.i..self.i + 4).ok_or("short \\u escape")?,
                            )
                            .map_err(|_| "bad \\u")?;
                            let code =
                                u32::from_str_radix(hex, 16).map_err(|_| "bad \\u escape")?;
                            self.i += 4;
                            let ch = char::from_u32(code)
                                .ok_or("surrogate escapes are not produced by xlin")?;
                            let mut buf = [0u8; 4];
                            out.extend_from_slice(ch.encode_utf8(&mut buf).as_bytes());
                        }
                        other => return Err(format!("bad escape \\{}", other as char)),
                    }
                }
                c if c < 0x20 => return Err("raw control character in string".to_string()),
                c => out.push(c),
            }
        }
    }
}

/// The shape a value must have. Objects must have exactly the listed keys.
pub enum Ty {
    Str,
    Uint,
    Bool,
    OptStr,
    OptUint,
    OptBool,
    Arr(Box<Ty>),
    OptArr(Box<Ty>),
    Obj(Vec<(&'static str, Ty)>),
    MapOf(Box<Ty>),
}

pub fn obj(fields: Vec<(&'static str, Ty)>) -> Ty {
    Ty::Obj(fields)
}

pub fn check(ty: &Ty, value: &J, path: &str) -> Result<(), String> {
    let bad = |want: &str| Err(format!("{path}: expected {want}, found {value:?}"));
    match (ty, value) {
        (Ty::Str, J::Str(_)) | (Ty::Uint, J::Num(_)) | (Ty::Bool, J::Bool(_)) => Ok(()),
        (Ty::OptStr, J::Str(_) | J::Null)
        | (Ty::OptUint, J::Num(_) | J::Null)
        | (Ty::OptBool, J::Bool(_) | J::Null) => Ok(()),
        (Ty::OptArr(_), J::Null) => Ok(()),
        (Ty::Arr(inner) | Ty::OptArr(inner), J::Arr(items)) => items
            .iter()
            .enumerate()
            .try_for_each(|(i, item)| check(inner, item, &format!("{path}[{i}]"))),
        (Ty::MapOf(inner), J::Obj(fields)) => fields
            .iter()
            .try_for_each(|(k, v)| check(inner, v, &format!("{path}.{k}"))),
        (Ty::Obj(spec), J::Obj(fields)) => {
            for (key, ty) in spec {
                let found = fields
                    .iter()
                    .find(|(k, _)| k == key)
                    .ok_or_else(|| format!("{path}: missing key '{key}'"))?;
                check(ty, &found.1, &format!("{path}.{key}"))?;
            }
            if let Some((extra, _)) = fields
                .iter()
                .find(|(k, _)| !spec.iter().any(|(s, _)| s == k))
            {
                return Err(format!("{path}: unexpected key '{extra}'"));
            }
            Ok(())
        }
        (Ty::Str, _) => bad("a string"),
        (Ty::Uint, _) => bad("an unsigned integer"),
        (Ty::Bool, _) => bad("true or false"),
        (Ty::OptStr, _) => bad("a string or null"),
        (Ty::OptUint, _) => bad("an unsigned integer or null"),
        (Ty::OptBool, _) => bad("true, false or null"),
        (Ty::Arr(_), _) => bad("an array"),
        (Ty::OptArr(_), _) => bad("an array or null"),
        (Ty::MapOf(_), _) | (Ty::Obj(_), _) => bad("an object"),
    }
}

/// Adds the two fields every report has.
fn report(command: &'static str, mut fields: Vec<(&'static str, Ty)>) -> (Ty, &'static str) {
    let mut all = vec![("schema", Ty::Uint), ("command", Ty::Str)];
    all.append(&mut fields);
    (Ty::Obj(all), command)
}

/// The schema of `xlin COMMAND --json`, and the value its `command` field must have.
pub fn schema_for(command: &str) -> (Ty, &'static str) {
    let opt_strs =
        |names: &[&'static str]| names.iter().map(|n| (*n, Ty::OptStr)).collect::<Vec<_>>();
    match command {
        "system info" => report(
            "system info",
            vec![
                (
                    "os",
                    obj(opt_strs(&[
                        "name",
                        "pretty_name",
                        "id",
                        "version",
                        "build_id",
                    ])),
                ),
                (
                    "kernel",
                    obj(vec![
                        ("release", Ty::OptStr),
                        ("is_xlin", Ty::OptBool),
                        ("cmdline", Ty::OptStr),
                    ]),
                ),
                ("architecture", Ty::Str),
                ("hostname", Ty::OptStr),
                ("uptime_seconds", Ty::OptUint),
                ("unavailable", Ty::MapOf(Box::new(Ty::Str))),
            ],
        ),
        "hardware info" => report(
            "hardware info",
            vec![
                (
                    "cpu",
                    obj(vec![
                        ("model", Ty::OptStr),
                        ("logical_processors", Ty::OptUint),
                    ]),
                ),
                (
                    "memory",
                    obj(vec![
                        ("total_bytes", Ty::OptUint),
                        ("available_bytes", Ty::OptUint),
                    ]),
                ),
                (
                    "machine",
                    obj(opt_strs(&[
                        "vendor",
                        "product",
                        "product_version",
                        "bios_version",
                        "bios_date",
                    ])),
                ),
                (
                    "disks",
                    Ty::Arr(Box::new(obj(vec![
                        ("name", Ty::Str),
                        ("size_bytes", Ty::OptUint),
                        ("model", Ty::OptStr),
                        ("removable", Ty::OptBool),
                    ]))),
                ),
                ("unavailable", Ty::MapOf(Box::new(Ty::Str))),
            ],
        ),
        "user info" => report(
            "user info",
            vec![
                ("current", Ty::Bool),
                ("name", Ty::OptStr),
                ("uid", Ty::Uint),
                ("gid", Ty::Uint),
                ("home", Ty::OptStr),
                ("shell", Ty::OptStr),
                ("groups", Ty::Arr(Box::new(Ty::Str))),
                (
                    "privilege",
                    obj(vec![("level", Ty::Str), ("sus", Ty::Str), ("sur", Ty::Str)]),
                ),
            ],
        ),
        "service list" => report(
            "service list",
            vec![
                ("failed_only", Ty::Bool),
                ("count", Ty::Uint),
                (
                    "services",
                    Ty::Arr(Box::new(obj(vec![
                        ("unit", Ty::Str),
                        ("load", Ty::Str),
                        ("active", Ty::Str),
                        ("sub", Ty::Str),
                        ("description", Ty::Str),
                    ]))),
                ),
            ],
        ),
        "process list" => report(
            "process list",
            vec![
                ("count", Ty::Uint),
                (
                    "processes",
                    Ty::Arr(Box::new(obj(vec![
                        ("pid", Ty::Uint),
                        ("ppid", Ty::Uint),
                        ("user", Ty::OptStr),
                        ("uid", Ty::OptUint),
                        ("state", Ty::Str),
                        ("rss_bytes", Ty::OptUint),
                        ("command", Ty::Str),
                    ]))),
                ),
            ],
        ),
        "security status" => report(
            "security status",
            vec![
                ("lsm", Ty::OptArr(Box::new(Ty::Str))),
                ("apparmor", obj(vec![("enabled", Ty::OptBool)])),
                ("lockdown", obj(vec![("mode", Ty::OptStr)])),
                ("module_signature_enforced", Ty::OptBool),
                ("hardening", Ty::MapOf(Box::new(Ty::OptStr))),
                ("unavailable", Ty::MapOf(Box::new(Ty::Str))),
            ],
        ),
        "prompt" => report("prompt", vec![("level", Ty::Str), ("symbol", Ty::Str)]),
        "sus status" | "sur status" => report(
            if command == "sus status" {
                "sus status"
            } else {
                "sur status"
            },
            vec![("active", Ty::Bool), ("seconds_left", Ty::OptUint)],
        ),
        "doctor" => report(
            "doctor",
            vec![
                (
                    "summary",
                    obj(vec![
                        ("ok", Ty::Uint),
                        ("warning", Ty::Uint),
                        ("error", Ty::Uint),
                    ]),
                ),
                (
                    "checks",
                    Ty::Arr(Box::new(obj(vec![
                        ("id", Ty::Str),
                        ("level", Ty::Str),
                        ("message", Ty::Str),
                    ]))),
                ),
            ],
        ),
        other => panic!("no schema for {other}"),
    }
}

#[test]
fn the_parser_accepts_and_rejects_what_it_should() {
    assert_eq!(
        parse("{\"a\": [1, null, true], \"b\": \"x\\ny\\u0041\"}").unwrap(),
        J::Obj(vec![
            ("a".into(), J::Arr(vec![J::Num(1), J::Null, J::Bool(true)])),
            ("b".into(), J::Str("x\nyA".into())),
        ])
    );
    for bad in [
        "",
        "{",
        "[1,]",
        "{\"a\":1,}",
        "\"x",
        "1.5",
        "-1",
        "01",
        "{\"a\":1,\"a\":2}",
        "[1] 2",
        "\"\\q\"",
        "nul",
        "{\"a\" 1}",
        "\"a\nb\"",
    ] {
        assert!(parse(bad).is_err(), "should reject: {bad:?}");
    }
}

#[test]
fn the_schema_checker_is_strict() {
    let ty = obj(vec![("a", Ty::Uint), ("b", Ty::OptStr)]);
    assert!(check(&ty, &parse("{\"a\":1,\"b\":null}").unwrap(), "$").is_ok());
    assert!(check(&ty, &parse("{\"a\":1}").unwrap(), "$")
        .unwrap_err()
        .contains("missing key 'b'"));
    assert!(
        check(&ty, &parse("{\"a\":1,\"b\":\"x\",\"c\":2}").unwrap(), "$")
            .unwrap_err()
            .contains("unexpected key 'c'")
    );
    assert!(check(&ty, &parse("{\"a\":\"1\",\"b\":null}").unwrap(), "$").is_err());
}
