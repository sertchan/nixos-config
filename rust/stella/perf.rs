#![forbid(unsafe_code)]

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, Write as _};
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;
use std::process::{Command, Stdio};

const PERF_BIN: &str = match option_env!("PERF_BIN") {
    Some(path) => path,
    None => "perf",
};

const SLEEP_BIN: &str = match option_env!("SLEEP_BIN") {
    Some(path) => path,
    None => "sleep",
};

const EVENTS_ROOT: &str = "/sys/bus/event_source/devices";
const PROM_TMP: &str = "/run/stella-metrics/perf.prom.tmp";
const PROM_DST: &str = "/run/stella-metrics/perf.prom";

fn engine_metric_name(class: &str) -> Option<&'static str> {
    match class {
        "rcs" => Some("render"),
        "vcs" => Some("video"),
        "vecs" => Some("video_enhance"),
        "bcs" => Some("copy"),
        "ccs" => Some("compute"),
        _ => None,
    }
}

fn discover_events(root: &Path) -> Vec<String> {
    let mut events = Vec::new();
    let Ok(devices) = fs::read_dir(root) else {
        events.push("instructions".to_owned());
        events.push("cycles".to_owned());
        return events;
    };

    let mut device_names: Vec<String> = devices
        .flatten()
        .filter_map(|entry| entry.file_name().into_string().ok())
        .collect();
    device_names.sort();

    for device in device_names {
        let events_dir = root.join(&device).join("events");
        let Ok(entries) = fs::read_dir(&events_dir) else {
            continue;
        };
        let mut names: Vec<String> = entries
            .flatten()
            .filter_map(|entry| entry.file_name().into_string().ok())
            .filter(|name| name.ends_with("-busy") || name == "data_read" || name == "data_write")
            .collect();
        names.sort();
        for name in names {
            events.push(format!("{device}/{name}/"));
        }
    }

    events.push("instructions".to_owned());
    events.push("cycles".to_owned());
    events
}

fn write_atomic(tmp: &Path, dst: &Path, data: &[u8]) {
    if let Ok(meta) = fs::symlink_metadata(tmp) {
        if meta.file_type().is_symlink() {
            return;
        }
        let _ = fs::remove_file(tmp);
    }

    let result = OpenOptions::new()
        .write(true)
        .create_new(true)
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

fn is_numeric_field(field: &str) -> bool {
    let trimmed = field.trim();
    let mut digits = false;
    let mut dots = 0u8;
    for b in trimmed.bytes() {
        if b.is_ascii_digit() {
            digits = true;
        } else if b == b'.' && dots == 0 {
            dots = 1;
        } else {
            return false;
        }
    }
    digits
}

fn parse_counter_u128(field: &str) -> Option<u128> {
    let trimmed = field.trim();
    if let Ok(v) = trimmed.parse::<u128>() {
        return Some(v);
    }
    let v = trimmed.parse::<f64>().ok()?;
    (v.is_finite() && v >= 0.0).then_some(v.round() as u128)
}

struct PerfState {
    last: f64,
    cur: f64,
    busy: BTreeMap<&'static str, f64>,
    rd: f64,
    wr: f64,
    seen_rd: bool,
    seen_wr: bool,
    ins: u128,
    cyc: u128,
    seen_ins: bool,
    out_buf: String,
}

impl PerfState {
    fn new() -> Self {
        Self {
            last: 0.0,
            cur: 0.0,
            busy: BTreeMap::new(),
            rd: 0.0,
            wr: 0.0,
            seen_rd: false,
            seen_wr: false,
            ins: 0,
            cyc: 0,
            seen_ins: false,
            out_buf: String::with_capacity(512),
        }
    }

    fn flush(&mut self, span: f64) -> Option<&str> {
        if !span.is_finite() || span <= 0.0 {
            return None;
        }

        self.out_buf.clear();
        let mut wrote = false;

        for (&label, &val) in &self.busy {
            let pct = (val / (span * 1e9) * 100.0).clamp(0.0, 100.0);
            let _ = writeln!(self.out_buf, "stella_gpu_{label}_busy_percent {pct:.2}");
            wrote = true;
        }
        if self.seen_rd {
            let rate = (self.rd * 1_048_576.0 / span).max(0.0);
            let _ = writeln!(
                self.out_buf,
                "stella_memory_read_bytes_per_second {rate:.0}"
            );
            wrote = true;
        }
        if self.seen_wr {
            let rate = (self.wr * 1_048_576.0 / span).max(0.0);
            let _ = writeln!(
                self.out_buf,
                "stella_memory_write_bytes_per_second {rate:.0}"
            );
            wrote = true;
        }
        if self.seen_ins {
            let _ = writeln!(
                self.out_buf,
                "stella_cpu_instructions_total {}\nstella_cpu_cycles_total {}",
                self.ins, self.cyc
            );
            wrote = true;
        }

        self.busy.clear();
        self.rd = 0.0;
        self.wr = 0.0;
        self.seen_rd = false;
        self.seen_wr = false;

        wrote.then_some(self.out_buf.as_str())
    }

    fn feed_line(&mut self, line: &str) -> Option<&str> {
        let mut fields = line.split(',');
        let ts_raw = fields.next()?;
        let val_raw = fields.next()?;
        let unit = fields.next().unwrap_or("");
        let event = fields.next().unwrap_or("");

        if !is_numeric_field(ts_raw) || !is_numeric_field(val_raw) {
            return None;
        }
        let ts: f64 = ts_raw.trim().parse().ok()?;
        let val: f64 = val_raw.trim().parse().ok()?;
        if !ts.is_finite() || !val.is_finite() {
            return None;
        }

        let mut flushed = false;
        if ts != self.cur {
            flushed = self.flush(self.cur - self.last).is_some();
            self.last = self.cur;
            self.cur = ts;
        }

        if event.contains("-busy") {
            if let Some(after_slash) = event.split('/').nth(1) {
                let without_busy = after_slash.strip_suffix("-busy").unwrap_or(after_slash);
                let class = without_busy.trim_end_matches(|c: char| c.is_ascii_digit());
                if let Some(label) = engine_metric_name(class) {
                    let entry = self.busy.entry(label).or_insert(0.0);
                    if val > *entry {
                        *entry = val;
                    }
                }
            }
        } else if event.contains("data_read") && unit.contains("MiB") {
            self.rd += val;
            self.seen_rd = true;
        } else if event.contains("data_write") && unit.contains("MiB") {
            self.wr += val;
            self.seen_wr = true;
        } else if event.contains("instructions") {
            if let Some(delta) = parse_counter_u128(val_raw) {
                self.ins = self.ins.saturating_add(delta);
                self.seen_ins = true;
            }
        } else if event.contains("cycles")
            && let Some(delta) = parse_counter_u128(val_raw)
        {
            self.cyc = self.cyc.saturating_add(delta);
        }

        flushed.then_some(self.out_buf.as_str())
    }
}

fn main() {
    let events = discover_events(Path::new(EVENTS_ROOT)).join(",");
    let Ok(mut child) = Command::new(PERF_BIN)
        .args([
            "stat", "-a", "-x,", "-I", "5000", "-e", &events, "--", SLEEP_BIN, "infinity",
        ])
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
    else {
        std::process::exit(1);
    };

    let Some(stderr) = child.stderr.take() else {
        std::process::exit(1);
    };

    let tmp = Path::new(PROM_TMP);
    let dst = Path::new(PROM_DST);
    let mut state = PerfState::new();
    let reader = BufReader::new(stderr);

    for line in reader.lines().map_while(Result::ok) {
        if let Some(payload) = state.feed_line(&line) {
            write_atomic(tmp, dst, payload.as_bytes());
        }
    }

    let _ = child.kill();
    let _ = child.wait();
    std::process::exit(1);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn perf_state_computes_gpu_memory_and_accumulates_cpu_totals() {
        let mut state = PerfState::new();
        assert!(
            state
                .feed_line("     5.000000000,2500000000,ns,i915/rcs0-busy/")
                .is_none()
        );
        assert!(
            state
                .feed_line("     5.000000000,6000000000,ns,i915/vcs0-busy/")
                .is_none()
        );
        assert!(
            state
                .feed_line("     5.000000000,50.0,MiB,uncore_imc_free_running/data_read/")
                .is_none()
        );
        assert!(
            state
                .feed_line("     5.000000000,25.0,MiB,uncore_imc_free_running/data_write/")
                .is_none()
        );
        assert!(
            state
                .feed_line("     5.000000000,1000,,instructions")
                .is_none()
        );
        assert!(state.feed_line("     5.000000000,2000,,cycles").is_none());

        let first = state
            .feed_line("    10.000000000,500,,instructions")
            .expect("interval transition flushes metrics");
        assert!(first.contains("stella_gpu_render_busy_percent 50.00\n"));
        assert!(first.contains("stella_gpu_video_busy_percent 100.00\n"));
        assert!(first.contains("stella_memory_read_bytes_per_second 10485760\n"));
        assert!(first.contains("stella_memory_write_bytes_per_second 5242880\n"));
        assert!(first.contains("stella_cpu_instructions_total 1000\n"));
        assert!(first.contains("stella_cpu_cycles_total 2000\n"));

        assert!(state.feed_line("    10.000000000,700,,cycles").is_none());
        let second = state
            .feed_line("    15.000000000,10,,instructions")
            .expect("second flush accumulates totals");
        assert!(second.contains("stella_cpu_instructions_total 1500\n"));
        assert!(second.contains("stella_cpu_cycles_total 2700\n"));
        assert!(!second.contains("stella_gpu_"));
        assert!(!second.contains("stella_memory_"));
    }

    #[test]
    fn perf_state_ignores_not_counted_lines() {
        let mut state = PerfState::new();
        assert!(
            state
                .feed_line("     5.000000000,<not counted>,,instructions")
                .is_none()
        );
        assert!(state.feed_line("# comment or header").is_none());
        assert!(state.feed_line(".,1.2.3,,instructions").is_none());
    }

    #[test]
    fn perf_state_preserves_exact_u128_precision_past_f64_limit() {
        let mut state = PerfState::new();
        assert!(
            state
                .feed_line("     5.000000000,9007199254740993,,instructions")
                .is_none()
        );
        assert!(
            state
                .feed_line("     5.000000000,9007199254740995,,cycles")
                .is_none()
        );
        let out = state.feed_line("    10.000000000,1,,instructions").unwrap();
        assert!(out.contains("stella_cpu_instructions_total 9007199254740993\n"));
        assert!(out.contains("stella_cpu_cycles_total 9007199254740995\n"));
    }
}
