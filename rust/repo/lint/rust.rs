use super::{Finding, emit_outcome};
use nixos_json::{Json, parse as parse_json};
use std::collections::HashSet;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const RUSTFMT_BIN: &str = match option_env!("RUSTFMT_BIN") {
    Some(v) => v,
    None => "rustfmt",
};
const CLIPPY_BIN: &str = match option_env!("CLIPPY_BIN") {
    Some(v) => v,
    None => "clippy-driver",
};
const WHY_INVENTORY: &str = "list every .rs file in nix/flake/checks.nix so clippy checks it";

fn collect_rs_files(root: &Path, dir: &Path, out: &mut Vec<String>) -> Result<(), String> {
    let entries =
        fs::read_dir(dir).map_err(|err| format!("failed to read {}: {err}", dir.display()))?;
    for entry in entries {
        let path = entry
            .map_err(|err| format!("failed to inspect {}: {err}", dir.display()))?
            .path();
        let meta = fs::symlink_metadata(&path)
            .map_err(|err| format!("failed to stat {}: {err}", path.display()))?;
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            collect_rs_files(root, &path, out)?;
        } else if path.extension().and_then(|e| e.to_str()) == Some("rs") {
            let rel = path
                .strip_prefix(root)
                .unwrap_or(&path)
                .to_string_lossy()
                .into_owned();
            out.push(rel);
        }
    }
    Ok(())
}

fn diff_rust_inventory(actual: &[String], expected: &[String]) -> Vec<Finding> {
    let actual_set: HashSet<&str> = actual.iter().map(String::as_str).collect();
    let expected_set: HashSet<&str> = expected.iter().map(String::as_str).collect();
    let mut findings = Vec::new();
    for path in actual {
        if !expected_set.contains(path.as_str()) {
            findings.push(Finding {
                rule: "rust-inventory",
                at: format!("rust/{path}"),
                found: "unlisted Rust source file".to_owned(),
                expected: "listed in nix/flake/checks.nix".to_owned(),
                why: WHY_INVENTORY,
                fix: "Add this path to jsonBinSources or plainBinSources in nix/flake/checks.nix."
                    .to_owned(),
            });
        }
    }
    for path in expected {
        if !actual_set.contains(path.as_str()) {
            findings.push(Finding {
                rule: "rust-inventory",
                at: format!("rust/{path}"),
                found: "listed in nix/flake/checks.nix but missing on disk".to_owned(),
                expected: "an existing Rust source file".to_owned(),
                why: WHY_INVENTORY,
                fix: "Remove the stale entry from nix/flake/checks.nix.".to_owned(),
            });
        }
    }
    findings
}

pub(super) fn run_rust_fmt(rust_dir: &Path, edition: &str, started: Instant) -> ExitCode {
    let mut files = Vec::new();
    if let Err(err) = collect_rs_files(rust_dir, rust_dir, &mut files) {
        eprintln!("nixos-lint: {err}");
        return ExitCode::from(2);
    }
    files.sort();
    if files.is_empty() {
        eprintln!(
            "nixos-lint: no Rust files found under {}",
            rust_dir.display()
        );
        return ExitCode::from(2);
    }

    let mut cmd = Command::new(RUSTFMT_BIN);
    cmd.args(["--edition", edition, "--check"]);
    for rel in &files {
        cmd.arg(rust_dir.join(rel));
    }

    match cmd.status() {
        Ok(status) if status.success() => {
            let secs = started.elapsed().as_secs_f64();
            println!("rust-fmt: ok, {} files in {secs:.2} s", files.len());
            ExitCode::SUCCESS
        }
        Ok(_) => ExitCode::FAILURE,
        Err(err) => {
            eprintln!("nixos-lint: failed to run {RUSTFMT_BIN}: {err}");
            ExitCode::from(2)
        }
    }
}

fn json_string_list(obj: &Json, key: &str) -> Result<Vec<String>, String> {
    let Some(items) = obj.get(key).and_then(Json::as_array) else {
        return Err(format!("clippy manifest missing array '{key}'"));
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(s) = item.as_str() else {
            return Err(format!("clippy manifest '{key}' contains non-string entry"));
        };
        out.push(s.to_owned());
    }
    Ok(out)
}

fn json_string(obj: &Json, key: &str) -> Result<String, String> {
    obj.get(key)
        .and_then(Json::as_str)
        .map(str::to_owned)
        .ok_or_else(|| format!("clippy manifest missing string '{key}'"))
}

struct TempDirGuard {
    path: PathBuf,
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn run_clippy_driver(args: &[String], src: &str) -> Result<(), String> {
    let status = Command::new(CLIPPY_BIN)
        .args(args)
        .status()
        .map_err(|err| format!("failed to run {CLIPPY_BIN} on {src}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("clippy-driver failed on {src} ({status})"))
    }
}

pub(super) fn run_rust_clippy(rust_dir: &Path, manifest_path: &Path, started: Instant) -> ExitCode {
    let raw = match fs::read(manifest_path) {
        Ok(bytes) => bytes,
        Err(err) => {
            eprintln!(
                "nixos-lint: failed to read {}: {err}",
                manifest_path.display()
            );
            return ExitCode::from(2);
        }
    };
    let Some(manifest) = parse_json(&raw) else {
        eprintln!("nixos-lint: invalid JSON in {}", manifest_path.display());
        return ExitCode::from(2);
    };

    let parsed = (|| -> Result<_, String> {
        Ok((
            json_string(&manifest, "edition")?,
            json_string_list(&manifest, "cfgFlags")?,
            json_string_list(&manifest, "clippyFlags")?,
            json_string(&manifest, "jsonLib")?,
            json_string(&manifest, "libSrc")?,
            json_string_list(&manifest, "jsonBins")?,
            json_string_list(&manifest, "plainBins")?,
            json_string_list(&manifest, "modules")?,
            json_string_list(&manifest, "harnessJsonBins")?,
            json_string_list(&manifest, "harnessPlainBins")?,
        ))
    })();

    let (
        edition,
        cfg_flags,
        clippy_flags,
        json_lib,
        lib_src,
        json_bins,
        plain_bins,
        modules,
        harness_json_bins,
        harness_plain_bins,
    ) = match parsed {
        Ok(v) => v,
        Err(err) => {
            eprintln!("nixos-lint: {err}");
            return ExitCode::from(2);
        }
    };

    let mut actual = Vec::new();
    if let Err(err) = collect_rs_files(rust_dir, rust_dir, &mut actual) {
        eprintln!("nixos-lint: {err}");
        return ExitCode::from(2);
    }
    actual.sort();

    let mut expected = modules;
    expected.push(lib_src.clone());
    expected.extend(json_bins.iter().cloned());
    expected.extend(plain_bins.iter().cloned());
    expected.sort();

    let inventory_findings = diff_rust_inventory(&actual, &expected);
    if !inventory_findings.is_empty() {
        return emit_outcome(
            "rust-clippy",
            &format!("{} Rust files", actual.len()),
            &inventory_findings,
            started,
        );
    }

    let scratch_dir = env::temp_dir().join(format!(
        "nixos-lint-clippy-{}-{}",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos())
    ));
    if let Err(err) = fs::create_dir_all(&scratch_dir) {
        eprintln!(
            "nixos-lint: failed to create {}: {err}",
            scratch_dir.display()
        );
        return ExitCode::from(2);
    }
    let _scratch_guard = TempDirGuard {
        path: scratch_dir.clone(),
    };

    let mut common = vec![
        "--emit=metadata".to_owned(),
        "--edition".to_owned(),
        edition,
    ];
    common.extend(cfg_flags);
    common.extend(clippy_flags);

    let extern_arg = format!("nixos_json={json_lib}");
    let run_target = |crate_type: &str,
                      src: &str,
                      use_json: bool,
                      harness: bool,
                      out_name: &str|
     -> Result<(), String> {
        let mut args = vec!["--crate-type".to_owned(), crate_type.to_owned()];
        args.extend(common.iter().cloned());
        if use_json {
            args.push("--extern".to_owned());
            args.push(extern_arg.clone());
        }
        if harness {
            args.push("--cfg".to_owned());
            args.push("harness".to_owned());
        }
        args.push("-o".to_owned());
        args.push(scratch_dir.join(out_name).to_string_lossy().into_owned());
        args.push(rust_dir.join(src).to_string_lossy().into_owned());
        run_clippy_driver(&args, src)
    };

    let mut targets = 0usize;
    if let Err(err) = run_target("rlib", &lib_src, false, false, "json.rmeta") {
        eprintln!("nixos-lint: {err}");
        return ExitCode::FAILURE;
    }
    targets += 1;

    for src in &json_bins {
        if let Err(err) = run_target("bin", src, true, false, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &harness_json_bins {
        if let Err(err) = run_target("bin", src, true, true, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &plain_bins {
        if let Err(err) = run_target("bin", src, false, false, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }
    for src in &harness_plain_bins {
        if let Err(err) = run_target("bin", src, false, true, "out.rmeta") {
            eprintln!("nixos-lint: {err}");
            return ExitCode::FAILURE;
        }
        targets += 1;
    }

    let secs = started.elapsed().as_secs_f64();
    println!("rust-clippy: ok, {targets} targets in {secs:.2} s");
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_rust_inventory_drift() {
        let actual = vec!["a.rs".to_owned(), "b.rs".to_owned()];
        let expected = vec!["a.rs".to_owned(), "c.rs".to_owned()];
        let findings = diff_rust_inventory(&actual, &expected);
        assert_eq!(findings.len(), 2);
        assert!(findings.iter().all(|f| f.rule == "rust-inventory"));
        assert!(diff_rust_inventory(&actual, &actual).is_empty());
    }
}
