#![forbid(unsafe_code)]

use nixos_json::{Json, parse as parse_json};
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

fn format_prom_from_json(device_name: &str, root: &Json) -> Option<String> {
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
        && let (Some(status_type), Some(status_code), Some(queue_id)) = (
            entry
                .get("status_field")
                .and_then(|sf| sf.get("status_code_type"))
                .and_then(Json::as_u128),
            entry
                .get("status_field")
                .and_then(|sf| sf.get("status_code"))
                .and_then(Json::as_u128),
            entry.get("submission_queue_id").and_then(Json::as_u128),
        )
        && let Some(code) = status_type
            .checked_mul(256)
            .and_then(|base| base.checked_add(status_code))
    {
        let _ = writeln!(out, "stella_nvme_last_error_code{label} {code}");
        let _ = writeln!(out, "stella_nvme_last_error_queue{label} {queue_id}");
    }

    Some(out)
}

#[cfg(test)]
fn format_prom(device_name: &str, smart_json: &[u8]) -> Option<String> {
    let root = parse_json(smart_json)?;
    format_prom_from_json(device_name, &root)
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
        let Some(root) = parse_json(&out.stdout) else {
            continue;
        };

        if let Some(lines) = format_prom_from_json(&dev_name, &root) {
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
