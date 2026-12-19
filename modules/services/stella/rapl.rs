#![forbid(unsafe_code)]

use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const POWERCAP_DIR: &str = "/sys/class/powercap";
const PROM_TMP: &str = "/run/stella-metrics/rapl.prom.tmp";
const PROM_DST: &str = "/run/stella-metrics/rapl.prom";
const RAW_TMP: &str = "/run/hostmetrics/rapl.tmp";
const RAW_DST: &str = "/run/hostmetrics/rapl";
const RAW_ORDER: [&str; 3] = ["intel-rapl:0", "intel-rapl:0:0", "intel-rapl:0:1"];
const PROM_BASES: [&str; 5] = ["package", "core", "uncore", "dram", "psys"];

struct Zone {
    dir: String,
    energy_path: PathBuf,
    base: String,
    index: String,
    max_uj: Option<u64>,
    in_prom: bool,
}

fn read_trimmed(path: &Path) -> Option<String> {
    let content = fs::read_to_string(path).ok()?;
    let trimmed = content.trim_end_matches(['\n', '\r']);
    if trimmed.is_empty() {
        return None;
    }
    Some(trimmed.to_owned())
}

fn read_u64(path: &Path) -> Option<u64> {
    let line = read_trimmed(path)?;
    if !line.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    line.parse::<u64>().ok()
}

fn strip_numeric_suffix(name: &str) -> &str {
    match name.rsplit_once('-') {
        Some((head, tail)) if !tail.is_empty() && tail.bytes().all(|b| b.is_ascii_digit()) => head,
        _ => name,
    }
}

fn is_safe_label(value: &str) -> bool {
    !value.is_empty()
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn discover_zones() -> Vec<Zone> {
    let entries = match fs::read_dir(POWERCAP_DIR) {
        Ok(entries) => entries,
        Err(_) => return Vec::new(),
    };

    let mut zones = Vec::new();
    for entry in entries.flatten() {
        let dir = match entry.file_name().into_string() {
            Ok(name) if name.starts_with("intel-rapl:") => name,
            _ => continue,
        };

        let index = match dir.rsplit_once(':') {
            Some((_, suffix)) if is_safe_label(suffix) => suffix.to_owned(),
            _ => continue,
        };

        let zone_dir = entry.path();
        let energy_path = zone_dir.join("energy_uj");
        let name = match read_trimmed(&zone_dir.join("name")) {
            Some(name) => name,
            None => continue,
        };
        if read_u64(&energy_path).is_none() {
            continue;
        }

        let base = strip_numeric_suffix(&name).to_owned();
        let in_prom = PROM_BASES.contains(&base.as_str());
        let max_uj = read_u64(&zone_dir.join("max_energy_range_uj"));

        zones.push(Zone {
            dir,
            energy_path,
            base,
            index,
            max_uj,
            in_prom,
        });
    }

    zones.sort_by(|a, b| a.dir.cmp(&b.dir));
    zones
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

fn main() {
    let zones = discover_zones();
    if zones.is_empty() {
        return;
    }

    let raw_indices: [Option<usize>; 3] = RAW_ORDER.map(|name| {
        zones
            .iter()
            .position(|zone| zone.dir == name && zone.max_uj.is_some())
    });

    let prom_tmp = Path::new(PROM_TMP);
    let prom_dst = Path::new(PROM_DST);
    let raw_tmp = Path::new(RAW_TMP);
    let raw_dst = Path::new(RAW_DST);

    let mut values: Vec<Option<u64>> = vec![None; zones.len()];
    let mut prom_buf = String::with_capacity(512);
    let mut raw_buf = String::with_capacity(128);

    loop {
        for (slot, zone) in values.iter_mut().zip(&zones) {
            *slot = read_u64(&zone.energy_path);
        }

        prom_buf.clear();
        for (zone, value) in zones.iter().zip(&values) {
            if !zone.in_prom {
                continue;
            }
            if let Some(uj) = *value {
                let _ = writeln!(
                    prom_buf,
                    "node_rapl_{}_joules_total{{index=\"{}\"}} {}.{:06}",
                    zone.base,
                    zone.index,
                    uj / 1_000_000,
                    uj % 1_000_000,
                );
            }
        }
        if !prom_buf.is_empty() {
            write_atomic(prom_tmp, prom_dst, prom_buf.as_bytes());
        }

        if let Ok(elapsed) = SystemTime::now().duration_since(UNIX_EPOCH) {
            raw_buf.clear();
            let _ = write!(raw_buf, "{}", elapsed.as_secs());
            let mut wrote_raw = false;
            for idx in raw_indices.into_iter().flatten() {
                if let (Some(uj), Some(max_uj)) = (values[idx], zones[idx].max_uj) {
                    let _ = write!(raw_buf, " {} {}", uj, max_uj);
                    wrote_raw = true;
                }
            }
            if wrote_raw {
                raw_buf.push('\n');
                write_atomic(raw_tmp, raw_dst, raw_buf.as_bytes());
            }
        }

        thread::sleep(Duration::from_secs(1));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;

    fn temp_dir(label: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("rapl-test-{}-{}", std::process::id(), label));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn strip_suffix_only_removes_numeric_tail() {
        assert_eq!(strip_numeric_suffix("package-0"), "package");
        assert_eq!(strip_numeric_suffix("dram-12"), "dram");
        assert_eq!(strip_numeric_suffix("core"), "core");
        assert_eq!(strip_numeric_suffix("foo-bar"), "foo-bar");
        assert_eq!(strip_numeric_suffix("pkg-"), "pkg-");
    }

    #[test]
    fn safe_label_rejects_injection_characters() {
        assert!(is_safe_label("0"));
        assert!(is_safe_label("cpu_0-1"));
        assert!(!is_safe_label(""));
        assert!(!is_safe_label("0\""));
        assert!(!is_safe_label("a/b"));
        assert!(!is_safe_label("a\nb"));
    }

    #[test]
    fn read_u64_requires_unsigned_ascii_digits() {
        let dir = temp_dir("read-u64");
        let path = dir.join("energy");

        fs::write(&path, "123456789\n").unwrap();
        assert_eq!(read_u64(&path), Some(123456789));

        for invalid in ["-1\n", "+5\n", " 5\n", "12abc\n", "\n", ""] {
            fs::write(&path, invalid).unwrap();
            assert_eq!(read_u64(&path), None);
        }

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn write_atomic_replaces_file_and_refuses_symlinks() {
        let dir = temp_dir("atomic");
        let tmp = dir.join("out.tmp");
        let dst = dir.join("out");

        write_atomic(&tmp, &dst, b"first\n");
        assert_eq!(fs::read_to_string(&dst).unwrap(), "first\n");
        assert!(!tmp.exists());

        write_atomic(&tmp, &dst, b"second\n");
        assert_eq!(fs::read_to_string(&dst).unwrap(), "second\n");

        let victim = dir.join("victim");
        fs::write(&victim, b"untouched").unwrap();
        symlink(&victim, &tmp).unwrap();
        write_atomic(&tmp, &dst, b"evil\n");
        assert_eq!(fs::read_to_string(&victim).unwrap(), "untouched");
        assert_eq!(fs::read_to_string(&dst).unwrap(), "second\n");

        let _ = fs::remove_dir_all(&dir);
    }
}
