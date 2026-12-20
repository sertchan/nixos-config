use super::{Finding, emit_outcome};
use nixos_json::{Json, parse as parse_json};
use std::fs;
use std::path::Path;
use std::process::ExitCode;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

pub(super) fn run_outdated(dir: &Path, grace_days: i64, started: Instant) -> ExitCode {
    let lock_path = dir.join("flake.lock");
    let raw = match fs::read(&lock_path) {
        Ok(bytes) => bytes,
        Err(err) => {
            eprintln!("nixos-lint: failed to read {}: {err}", lock_path.display());
            return ExitCode::from(2);
        }
    };
    let Some(root) = parse_json(&raw) else {
        eprintln!("nixos-lint: invalid JSON in {}", lock_path.display());
        return ExitCode::from(2);
    };
    let Some(nodes) = root.get("nodes").and_then(Json::as_object) else {
        eprintln!("nixos-lint: missing nodes in {}", lock_path.display());
        return ExitCode::from(2);
    };

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
        .cast_signed();

    let mut findings = Vec::new();
    let mut checked = 0usize;

    for (name, node) in nodes {
        if name == "root" {
            continue;
        }
        let Some(last_mod) = node
            .get("locked")
            .and_then(|l| l.get("lastModified"))
            .and_then(Json::as_i64)
        else {
            continue;
        };
        checked += 1;
        let age_days = (now - last_mod).max(0) as f64 / 86_400.0;
        println!("  {name:<20} {age_days:6.2} d");
        if age_days > grace_days as f64 {
            findings.push(Finding {
                rule: "outdated-input",
                at: format!("flake.lock input {name}"),
                found: format!("{age_days:.2} days old"),
                expected: format!("at most {grace_days} days old"),
                why: "Stale flake inputs drift away from security fixes and upstream nixpkgs.",
                fix: "Run nix flake update, verify all gates, commit and push.".to_owned(),
            });
        }
    }

    emit_outcome(
        "outdated",
        &format!("{checked} flake input(s)"),
        &findings,
        started,
    )
}
