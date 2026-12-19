#![forbid(unsafe_code)]

use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::{BufRead, BufReader, Write as _};
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::time::{SystemTime, UNIX_EPOCH};

const STDBUF_BIN: &str = match option_env!("STDBUF_BIN") {
    Some(path) => path,
    None => "stdbuf",
};

const TURBOSTAT_BIN: &str = match option_env!("TURBOSTAT_BIN") {
    Some(path) => path,
    None => "turbostat",
};

const PROM_TMP: &str = "/run/stella-metrics/cpu.prom.tmp";
const PROM_DST: &str = "/run/stella-metrics/cpu.prom";
const RAW_TMP: &str = "/run/hostmetrics-cpu/turbostat.tmp";
const RAW_DST: &str = "/run/hostmetrics-cpu/turbostat";

fn is_unsigned_decimal(value: &str) -> bool {
    let mut digits = false;
    let mut dots = 0u8;
    for b in value.bytes() {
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

fn is_signed_decimal(value: &str) -> bool {
    let rest = value.strip_prefix('-').unwrap_or(value);
    is_unsigned_decimal(rest)
}

fn is_deep_pkg_cstate(column: &str) -> bool {
    let suffix = column
        .strip_prefix("Pkg%pc")
        .or_else(|| column.strip_prefix("Pk%pc"));
    matches!(suffix, Some("6" | "7" | "8" | "9" | "10"))
}

fn core_cstate_number(column: &str) -> Option<u32> {
    let tail = column.strip_prefix("CPU%c")?;
    if !tail.is_empty() && tail.bytes().all(|b| b.is_ascii_digit()) {
        tail.parse().ok()
    } else {
        None
    }
}

fn push_metric(prom: &mut String, metric: &str, raw_val: &str) {
    if is_unsigned_decimal(raw_val) {
        let _ = writeln!(prom, "{metric} {raw_val}");
    }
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

struct TurbostatParser {
    header: String,
    col_bzy_mhz: Option<usize>,
    col_pkg_pct: Option<usize>,
    col_pkg_pc2: Option<usize>,
    col_unc_mhz: Option<usize>,
    col_llc_hit: Option<usize>,
    col_llc_mrps: Option<usize>,
    col_gfx_rc6: Option<usize>,
    col_gfx_mhz: Option<usize>,
    deep_indices: Vec<usize>,
    deepest_core_index: Option<usize>,
}

struct ParsedSample {
    raw: String,
    prom: Option<String>,
}

impl TurbostatParser {
    fn new() -> Self {
        Self {
            header: String::new(),
            col_bzy_mhz: None,
            col_pkg_pct: None,
            col_pkg_pc2: None,
            col_unc_mhz: None,
            col_llc_hit: None,
            col_llc_mrps: None,
            col_gfx_rc6: None,
            col_gfx_mhz: None,
            deep_indices: Vec::new(),
            deepest_core_index: None,
        }
    }

    fn set_header(&mut self, line: &str) {
        self.header = line.to_owned();
        self.col_bzy_mhz = None;
        self.col_pkg_pct = None;
        self.col_pkg_pc2 = None;
        self.col_unc_mhz = None;
        self.col_llc_hit = None;
        self.col_llc_mrps = None;
        self.col_gfx_rc6 = None;
        self.col_gfx_mhz = None;
        self.deep_indices.clear();
        let mut best_core: Option<(u32, usize)> = None;

        for (idx, col) in line.split('\t').enumerate() {
            match col {
                "Bzy_MHz" => self.col_bzy_mhz = Some(idx),
                "PKG_%" => self.col_pkg_pct = Some(idx),
                "Pkg%pc2" => self.col_pkg_pc2 = Some(idx),
                "UncMHz" => self.col_unc_mhz = Some(idx),
                "LLC%hit" => self.col_llc_hit = Some(idx),
                "LLCMRPS" => self.col_llc_mrps = Some(idx),
                "GFX%rc6" => self.col_gfx_rc6 = Some(idx),
                "GFXMHz" => self.col_gfx_mhz = Some(idx),
                _ => {}
            }
            if is_deep_pkg_cstate(col) {
                self.deep_indices.push(idx);
            }
            if let Some(num) = core_cstate_number(col)
                && best_core.is_none_or(|(best, _)| num > best)
            {
                best_core = Some((num, idx));
            }
        }
        self.deepest_core_index = best_core.map(|(_, idx)| idx);
    }

    fn feed_line(&mut self, line: &str, epoch_secs: u64) -> Option<ParsedSample> {
        if line.contains("Bzy_MHz") {
            self.set_header(line);
            return None;
        }

        if self.header.is_empty() {
            return None;
        }

        let fields: Vec<&str> = line.split('\t').collect();
        if fields.len() < 2 || !is_signed_decimal(fields[0]) {
            return None;
        }

        let raw = format!("{}\n{}\nat {}\n", self.header, line, epoch_secs);
        let cell =
            |slot: Option<usize>| -> Option<&str> { slot.and_then(|idx| fields.get(idx).copied()) };

        let mut prom = String::with_capacity(512);

        if let Some(v) = cell(self.col_bzy_mhz) {
            push_metric(&mut prom, "stella_cpu_busy_mhz", v);
        }
        if let Some(v) = cell(self.col_pkg_pct) {
            push_metric(&mut prom, "stella_cpu_package_power_limited_percent", v);
        }
        if let Some(v) = cell(self.col_pkg_pc2) {
            push_metric(&mut prom, "stella_cpu_package_c2_percent", v);
        }

        let mut deep_sum = 0.0_f64;
        let mut deep_seen = false;
        for &idx in &self.deep_indices {
            if let Some(&val) = fields.get(idx)
                && is_unsigned_decimal(val)
                && let Ok(parsed) = val.parse::<f64>()
                && parsed.is_finite()
            {
                deep_sum += parsed;
                deep_seen = true;
            }
        }
        if deep_seen {
            let clamped = deep_sum.clamp(0.0, 100.0);
            let _ = writeln!(prom, "stella_cpu_package_deep_idle_percent {clamped:.2}");
        }

        if let Some(v) = cell(self.deepest_core_index) {
            push_metric(&mut prom, "stella_cpu_core_deepest_idle_percent", v);
        }
        if let Some(v) = cell(self.col_unc_mhz) {
            push_metric(&mut prom, "stella_cpu_uncore_mhz", v);
        }
        if let Some(v) = cell(self.col_llc_hit) {
            push_metric(&mut prom, "stella_cpu_llc_hit_percent", v);
        }
        if let Some(v) = cell(self.col_llc_mrps)
            && is_unsigned_decimal(v)
            && let Ok(mrps) = v.parse::<f64>()
            && mrps.is_finite()
        {
            let refs = mrps * 1_000_000.0;
            let _ = writeln!(prom, "stella_cpu_llc_references_per_second {refs:.0}");
        }
        if let Some(v) = cell(self.col_gfx_rc6)
            && is_unsigned_decimal(v)
            && let Ok(rc6) = v.parse::<f64>()
            && rc6.is_finite()
        {
            let busy = (100.0 - rc6).clamp(0.0, 100.0);
            let _ = writeln!(prom, "stella_gpu_busy_percent {busy:.2}");
        }
        if let Some(v) = cell(self.col_gfx_mhz) {
            push_metric(&mut prom, "stella_gpu_mhz", v);
        }

        Some(ParsedSample {
            raw,
            prom: if prom.is_empty() { None } else { Some(prom) },
        })
    }
}

fn main() {
    let Ok(mut child) = Command::new(STDBUF_BIN)
        .args([
            "-oL",
            TURBOSTAT_BIN,
            "--quiet",
            "--Summary",
            "--interval",
            "5",
        ])
        .stdout(Stdio::piped())
        .spawn()
    else {
        std::process::exit(1);
    };

    let Some(stdout) = child.stdout.take() else {
        std::process::exit(1);
    };

    let prom_tmp = Path::new(PROM_TMP);
    let prom_dst = Path::new(PROM_DST);
    let raw_tmp = Path::new(RAW_TMP);
    let raw_dst = Path::new(RAW_DST);

    let mut parser = TurbostatParser::new();
    let reader = BufReader::new(stdout);

    for line in reader.lines().map_while(Result::ok) {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        if let Some(sample) = parser.feed_line(&line, now) {
            write_atomic(raw_tmp, raw_dst, sample.raw.as_bytes());
            if let Some(prom) = sample.prom {
                write_atomic(prom_tmp, prom_dst, prom.as_bytes());
            }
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
    fn parser_extracts_prometheus_and_raw_snapshot() {
        let header = "Avg_MHz\tBzy_MHz\tLLCMRPS\tLLC%hit\tCPU%c1\tCPU%c7\tGFX%rc6\tGFXMHz\tPkg%pc2\tPkg%pc6\tPk%pc10\tPKG_%\tUncMHz";
        let row = "8\t2728\t2\t36.59\t0.53\t98.44\tnan\t350\t4.77\t12.50\t3.25\t0.00\t3300";

        let mut parser = TurbostatParser::new();
        assert!(parser.feed_line(header, 1000).is_none());

        let sample = parser.feed_line(row, 1005).expect("data row emits sample");
        assert_eq!(sample.raw, format!("{header}\n{row}\nat 1005\n"));

        let prom = sample.prom.expect("prometheus payload present");
        assert!(prom.contains("stella_cpu_busy_mhz 2728\n"));
        assert!(prom.contains("stella_cpu_package_power_limited_percent 0.00\n"));
        assert!(prom.contains("stella_cpu_package_c2_percent 4.77\n"));
        assert!(prom.contains("stella_cpu_package_deep_idle_percent 15.75\n"));
        assert!(prom.contains("stella_cpu_core_deepest_idle_percent 98.44\n"));
        assert!(prom.contains("stella_cpu_uncore_mhz 3300\n"));
        assert!(prom.contains("stella_cpu_llc_hit_percent 36.59\n"));
        assert!(prom.contains("stella_cpu_llc_references_per_second 2000000\n"));
        assert!(prom.contains("stella_gpu_mhz 350\n"));
        assert!(!prom.contains("stella_gpu_busy_percent"));
    }

    #[test]
    fn parser_computes_gpu_busy_when_rc6_is_numeric() {
        let header = "Avg_MHz\tBzy_MHz\tGFX%rc6";
        let row = "10\t2000\t82.40";

        let mut parser = TurbostatParser::new();
        parser.feed_line(header, 1);
        let sample = parser.feed_line(row, 2).unwrap();
        let prom = sample.prom.unwrap();
        assert!(prom.contains("stella_gpu_busy_percent 17.60\n"));

        let over = parser.feed_line("10\t2000\t100.40", 3).unwrap();
        assert!(
            over.prom
                .unwrap()
                .contains("stella_gpu_busy_percent 0.00\n")
        );

        for bad in ["", ".", "..", "1.2.3", "-", "-.", "---", "inf", "nan"] {
            assert!(!is_unsigned_decimal(bad));
        }
        assert!(is_signed_decimal("-12.5"));
        assert!(!is_signed_decimal("--1"));
    }
}
