#![forbid(unsafe_code)]

use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;
use std::process::{Command, Stdio};

const SMARTCTL_BIN: &str = match option_env!("SMARTCTL_BIN") {
    Some(v) => v,
    None => "smartctl",
};

const JQ_BIN: &str = match option_env!("JQ_BIN") {
    Some(v) => v,
    None => "jq",
};

const NVME_JQ: &str = match option_env!("NVME_JQ") {
    Some(v) => v,
    None => "nvme.jq",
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

fn format_prom(device_name: &str, smart_json: &[u8]) -> Option<Vec<u8>> {
    let mut child = Command::new(JQ_BIN)
        .args(["-r", "--arg", "d", device_name, "-f", NVME_JQ])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(smart_json);
    }
    let output = child.wait_with_output().ok()?;
    if output.status.success() && !output.stdout.is_empty() {
        Some(output.stdout)
    } else {
        None
    }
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
            prom.extend_from_slice(&lines);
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
