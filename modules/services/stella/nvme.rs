#![forbid(unsafe_code)]

use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;
use std::process::Command;

const SMARTCTL_BIN: &str = match option_env!("SMARTCTL_BIN") {
    Some(v) => v,
    None => "smartctl",
};

const HOSTMETRICS_DIR: &str = match option_env!("HOSTMETRICS_DIR") {
    Some(v) => v,
    None => "/run/hostmetrics",
};

const METRICS_DIR: &str = match option_env!("METRICS_DIR") {
    Some(v) => v,
    None => "/run/stella-metrics",
};

const MAX_JSON_DEPTH: usize = 64;

enum Json {
    Null,
    Bool,
    Number(String),
    Str,
    Array(Vec<Json>),
    Object(Vec<(String, Json)>),
}

impl Json {
    fn get(&self, key: &str) -> Option<&Json> {
        match self {
            Json::Object(entries) => entries.iter().find(|(k, _)| k == key).map(|(_, v)| v),
            _ => None,
        }
    }

    fn index(&self, idx: usize) -> Option<&Json> {
        match self {
            Json::Array(items) => items.get(idx),
            _ => None,
        }
    }

    fn as_u128(&self) -> Option<u128> {
        match self {
            Json::Number(raw) => raw.parse::<u128>().ok(),
            _ => None,
        }
    }
}

struct Parser<'a> {
    src: &'a [u8],
    pos: usize,
}

impl<'a> Parser<'a> {
    fn new(src: &'a [u8]) -> Self {
        Self { src, pos: 0 }
    }

    fn skip_ws(&mut self) {
        while let Some(&b) = self.src.get(self.pos) {
            if matches!(b, b' ' | b'\t' | b'\n' | b'\r') {
                self.pos += 1;
            } else {
                break;
            }
        }
    }

    fn peek(&self) -> Option<u8> {
        self.src.get(self.pos).copied()
    }

    fn eat(&mut self, expected: &[u8]) -> bool {
        if self.src[self.pos..].starts_with(expected) {
            self.pos += expected.len();
            true
        } else {
            false
        }
    }

    fn parse_string(&mut self) -> Option<String> {
        if self.peek()? != b'"' {
            return None;
        }
        self.pos += 1;
        let mut out = String::new();
        while let Some(&b) = self.src.get(self.pos) {
            self.pos += 1;
            match b {
                b'"' => return Some(out),
                b'\\' => {
                    let esc = *self.src.get(self.pos)?;
                    self.pos += 1;
                    match esc {
                        b'"' => out.push('"'),
                        b'\\' => out.push('\\'),
                        b'/' => out.push('/'),
                        b'b' => out.push('\u{0008}'),
                        b'f' => out.push('\u{000C}'),
                        b'n' => out.push('\n'),
                        b'r' => out.push('\r'),
                        b't' => out.push('\t'),
                        b'u' => {
                            let hex = self.src.get(self.pos..self.pos + 4)?;
                            self.pos += 4;
                            let code =
                                u32::from_str_radix(std::str::from_utf8(hex).ok()?, 16).ok()?;
                            if let Some(ch) = char::from_u32(code) {
                                out.push(ch);
                            }
                        }
                        _ => return None,
                    }
                }
                c if c < 0x20 => return None,
                c if c < 0x80 => out.push(c as char),
                _ => {
                    let start = self.pos - 1;
                    while self.src.get(self.pos).is_some_and(|&x| (x & 0xC0) == 0x80) {
                        self.pos += 1;
                    }
                    let slice = std::str::from_utf8(&self.src[start..self.pos]).ok()?;
                    out.push_str(slice);
                }
            }
        }
        None
    }

    fn parse_number(&mut self) -> Option<String> {
        let start = self.pos;
        if self.peek() == Some(b'-') {
            self.pos += 1;
        }
        let digits_start = self.pos;
        while self.peek().is_some_and(|b| b.is_ascii_digit()) {
            self.pos += 1;
        }
        if self.pos == digits_start {
            return None;
        }
        if self.peek() == Some(b'.') {
            self.pos += 1;
            let frac_start = self.pos;
            while self.peek().is_some_and(|b| b.is_ascii_digit()) {
                self.pos += 1;
            }
            if self.pos == frac_start {
                return None;
            }
        }
        if matches!(self.peek(), Some(b'e' | b'E')) {
            self.pos += 1;
            if matches!(self.peek(), Some(b'+' | b'-')) {
                self.pos += 1;
            }
            let exp_start = self.pos;
            while self.peek().is_some_and(|b| b.is_ascii_digit()) {
                self.pos += 1;
            }
            if self.pos == exp_start {
                return None;
            }
        }
        std::str::from_utf8(&self.src[start..self.pos])
            .ok()
            .map(str::to_owned)
    }

    fn parse_value(&mut self, depth: usize) -> Option<Json> {
        if depth > MAX_JSON_DEPTH {
            return None;
        }
        self.skip_ws();
        match self.peek()? {
            b'n' => self.eat(b"null").then_some(Json::Null),
            b't' => self.eat(b"true").then_some(Json::Bool),
            b'f' => self.eat(b"false").then_some(Json::Bool),
            b'"' => {
                self.parse_string()?;
                Some(Json::Str)
            }
            b'-' | b'0'..=b'9' => self.parse_number().map(Json::Number),
            b'[' => {
                self.pos += 1;
                let mut items = Vec::new();
                self.skip_ws();
                if self.peek() == Some(b']') {
                    self.pos += 1;
                    return Some(Json::Array(items));
                }
                loop {
                    items.push(self.parse_value(depth + 1)?);
                    self.skip_ws();
                    match self.peek()? {
                        b',' => self.pos += 1,
                        b']' => {
                            self.pos += 1;
                            return Some(Json::Array(items));
                        }
                        _ => return None,
                    }
                }
            }
            b'{' => {
                self.pos += 1;
                let mut entries = Vec::new();
                self.skip_ws();
                if self.peek() == Some(b'}') {
                    self.pos += 1;
                    return Some(Json::Object(entries));
                }
                loop {
                    self.skip_ws();
                    let key = self.parse_string()?;
                    self.skip_ws();
                    if self.peek()? != b':' {
                        return None;
                    }
                    self.pos += 1;
                    let val = self.parse_value(depth + 1)?;
                    entries.push((key, val));
                    self.skip_ws();
                    match self.peek()? {
                        b',' => self.pos += 1,
                        b'}' => {
                            self.pos += 1;
                            return Some(Json::Object(entries));
                        }
                        _ => return None,
                    }
                }
            }
            _ => None,
        }
    }
}

fn parse_json(src: &[u8]) -> Option<Json> {
    let mut parser = Parser::new(src);
    let value = parser.parse_value(0)?;
    parser.skip_ws();
    (parser.pos == src.len()).then_some(value)
}

fn write_atomic(tmp: &Path, dst: &Path, data: &[u8]) {
    if let Ok(meta) = fs::symlink_metadata(tmp) {
        if meta.file_type().is_symlink() {
            return;
        }
    }

    let result = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o644)
        .open(tmp)
        .and_then(|mut file| file.write_all(data));

    if result.is_err() {
        let _ = fs::remove_file(tmp);
        return;
    }

    if fs::rename(tmp, dst).is_err() {
        let _ = fs::remove_file(tmp);
    }
}

fn format_prom(device_name: &str, smart_json: &[u8]) -> Option<String> {
    let root = parse_json(smart_json)?;
    let health = root.get("nvme_smart_health_information_log")?;
    if matches!(health, Json::Null) {
        return None;
    }

    let written = health
        .get("data_units_written")?
        .as_u128()?
        .checked_mul(512_000)?;
    let read = health
        .get("data_units_read")?
        .as_u128()?
        .checked_mul(512_000)?;
    let pct_used = health.get("percentage_used")?.as_u128()?;
    let spare = health.get("available_spare")?.as_u128()?;
    let media_errors = health.get("media_errors")?.as_u128()?;
    let err_entries = health.get("num_err_log_entries")?.as_u128()?;

    let label = format!("{{device=\"{device_name}\"}}");
    let mut out = String::with_capacity(512);
    let _ = writeln!(out, "stella_nvme_written_bytes_total{label} {written}");
    let _ = writeln!(out, "stella_nvme_read_bytes_total{label} {read}");
    let _ = writeln!(out, "stella_nvme_percentage_used{label} {pct_used}");
    let _ = writeln!(out, "stella_nvme_available_spare_percent{label} {spare}");
    let _ = writeln!(out, "stella_nvme_media_errors_total{label} {media_errors}");
    let _ = writeln!(
        out,
        "stella_nvme_error_log_entries_total{label} {err_entries}"
    );

    if let Some(entry) = root
        .get("nvme_error_information_log")
        .and_then(|log| log.get("table"))
        .and_then(|table| table.index(0))
    {
        if let (Some(status_type), Some(status_code), Some(queue_id)) = (
            entry
                .get("status_field")
                .and_then(|sf| sf.get("status_code_type"))
                .and_then(Json::as_u128),
            entry
                .get("status_field")
                .and_then(|sf| sf.get("status_code"))
                .and_then(Json::as_u128),
            entry.get("submission_queue_id").and_then(Json::as_u128),
        ) {
            let code = status_type * 256 + status_code;
            let _ = writeln!(out, "stella_nvme_last_error_code{label} {code}");
            let _ = writeln!(out, "stella_nvme_last_error_queue{label} {queue_id}");
        }
    }

    Some(out)
}

fn main() {
    let hostmetrics = Path::new(HOSTMETRICS_DIR);
    let metrics = Path::new(METRICS_DIR);
    let mut prom = Vec::new();

    for idx in 0..=9u8 {
        let dev_name = format!("nvme{idx}");
        let dev_path = format!("/dev/{dev_name}");
        if !Path::new(&dev_path).exists() {
            continue;
        }

        let Ok(out) = Command::new(SMARTCTL_BIN)
            .args(["--json=c", "--all", &dev_path])
            .output()
        else {
            continue;
        };
        if out.stdout.is_empty() {
            continue;
        }

        if let Some(lines) = format_prom(&dev_name, &out.stdout) {
            prom.extend_from_slice(lines.as_bytes());
        }

        if idx == 0 {
            write_atomic(
                &hostmetrics.join("smart.json.tmp"),
                &hostmetrics.join("smart.json"),
                &out.stdout,
            );
        }
    }

    if !prom.is_empty() {
        write_atomic(
            &metrics.join("nvme.prom.tmp"),
            &metrics.join("nvme.prom"),
            &prom,
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_smart_health_and_last_error_entry() {
        let sample = br#"{
            "model_name": "CT250P2SSD8",
            "nvme_smart_health_information_log": {
                "data_units_written": 40637006,
                "data_units_read": 54119032,
                "percentage_used": 6,
                "available_spare": 100,
                "media_errors": 0,
                "num_err_log_entries": 29020
            },
            "nvme_error_information_log": {
                "table": [
                    {
                        "submission_queue_id": 0,
                        "status_field": {
                            "status_code_type": 0,
                            "status_code": 2,
                            "do_not_retry": false
                        }
                    }
                ]
            },
            "nvme_self_test_log": {
                "nsid": -1,
                "ratio": 1.25e-03
            }
        }"#;
        let out = format_prom("nvme0", sample).unwrap();
        let expected = concat!(
            "stella_nvme_written_bytes_total{device=\"nvme0\"} 20806147072000\n",
            "stella_nvme_read_bytes_total{device=\"nvme0\"} 27708944384000\n",
            "stella_nvme_percentage_used{device=\"nvme0\"} 6\n",
            "stella_nvme_available_spare_percent{device=\"nvme0\"} 100\n",
            "stella_nvme_media_errors_total{device=\"nvme0\"} 0\n",
            "stella_nvme_error_log_entries_total{device=\"nvme0\"} 29020\n",
            "stella_nvme_last_error_code{device=\"nvme0\"} 2\n",
            "stella_nvme_last_error_queue{device=\"nvme0\"} 0\n",
        );
        assert_eq!(out, expected);
    }

    #[test]
    fn omits_last_error_lines_when_error_table_is_empty() {
        let sample = br#"{
            "nvme_smart_health_information_log": {
                "data_units_written": 10,
                "data_units_read": 20,
                "percentage_used": 1,
                "available_spare": 99,
                "media_errors": 0,
                "num_err_log_entries": 0
            },
            "nvme_error_information_log": {"table": []}
        }"#;
        let out = format_prom("nvme1", sample).unwrap();
        assert!(!out.contains("stella_nvme_last_error_code"));
        assert!(out.contains("stella_nvme_written_bytes_total{device=\"nvme1\"} 5120000\n"));
    }

    #[test]
    fn returns_none_when_health_log_missing_or_null() {
        assert!(format_prom("nvme0", br#"{}"#).is_none());
        assert!(format_prom("nvme0", br#"{"nvme_smart_health_information_log": null}"#).is_none());
    }
}
