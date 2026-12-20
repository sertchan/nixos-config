#![forbid(unsafe_code)]

use std::collections::BTreeSet;
use std::fmt::Write as _;
use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::process::{self, Command};
use std::thread;
use std::time::Duration;

const UNIT: &str = match option_env!("SU_UNIT") {
    Some(v) => v,
    None => "signed-upgrade",
};

const STATE_DIR: &str = match option_env!("SU_STATE_DIR") {
    Some(v) => v,
    None => "/var/lib/signed-upgrade",
};

const REPOSITORY: &str = match option_env!("SU_REPOSITORY") {
    Some(v) => v,
    None => "",
};

const BRANCH: &str = match option_env!("SU_BRANCH") {
    Some(v) => v,
    None => "main",
};

const HOST: &str = match option_env!("SU_HOST") {
    Some(v) => v,
    None => "",
};

const FINGERPRINT: &str = match option_env!("SU_FINGERPRINT") {
    Some(v) => v,
    None => "",
};

const KEY_PATH: &str = match option_env!("SU_KEY_PATH") {
    Some(v) => v,
    None => "",
};

const RESOLVER_PROBE: &str = match option_env!("SU_RESOLVER_PROBE") {
    Some(v) => v,
    None => "example.com",
};

const SWITCH_TIMEOUT_RAW: &str = match option_env!("SU_SWITCH_TIMEOUT") {
    Some(v) => v,
    None => "300",
};

const KILL_GRACE_RAW: &str = match option_env!("SU_KILL_GRACE") {
    Some(v) => v,
    None => "30",
};

const ATTEMPTS_RAW: &str = match option_env!("SU_ATTEMPTS") {
    Some(v) => v,
    None => "12",
};

const RETRY_SECS_RAW: &str = match option_env!("SU_RETRY_SECS") {
    Some(v) => v,
    None => "5",
};

const TOOL_PATH: &str = match option_env!("SU_TOOL_PATH") {
    Some(v) => v,
    None => "",
};

struct Config {
    unit: String,
    state_dir: PathBuf,
    current_system: PathBuf,
    repository: String,
    branch: String,
    host: String,
    fingerprint: String,
    key_path: PathBuf,
    resolver_probe: String,
    switch_timeout: u64,
    kill_grace: u64,
    attempts: u32,
    retry_secs: u64,
    tool_path: String,
}

#[cfg(not(harness))]
fn build_tool_path() -> String {
    match std::env::var("PATH") {
        Ok(existing) if !existing.is_empty() && !TOOL_PATH.is_empty() => {
            format!("{TOOL_PATH}:{existing}")
        }
        Ok(existing) if !existing.is_empty() => existing,
        _ => TOOL_PATH.to_owned(),
    }
}

#[cfg(not(harness))]
fn load_config() -> Config {
    Config {
        unit: UNIT.to_owned(),
        state_dir: PathBuf::from(STATE_DIR),
        current_system: PathBuf::from("/run/current-system"),
        repository: REPOSITORY.to_owned(),
        branch: BRANCH.to_owned(),
        host: HOST.to_owned(),
        fingerprint: FINGERPRINT.to_owned(),
        key_path: PathBuf::from(KEY_PATH),
        resolver_probe: RESOLVER_PROBE.to_owned(),
        switch_timeout: SWITCH_TIMEOUT_RAW.parse().unwrap_or(300),
        kill_grace: KILL_GRACE_RAW.parse().unwrap_or(30),
        attempts: ATTEMPTS_RAW.parse().unwrap_or(12),
        retry_secs: RETRY_SECS_RAW.parse().unwrap_or(5),
        tool_path: build_tool_path(),
    }
}

#[cfg(harness)]
fn load_config() -> Config {
    let env_or =
        |key: &str, fallback: &str| std::env::var(key).unwrap_or_else(|_| fallback.to_owned());
    Config {
        unit: UNIT.to_owned(),
        state_dir: PathBuf::from(env_or("HARNESS_STATE_DIR", STATE_DIR)),
        current_system: PathBuf::from(env_or("HARNESS_CURRENT_SYSTEM", "/run/current-system")),
        repository: env_or("HARNESS_REPOSITORY", REPOSITORY),
        branch: env_or("HARNESS_BRANCH", BRANCH),
        host: env_or("HARNESS_HOST", HOST),
        fingerprint: env_or("HARNESS_FINGERPRINT", FINGERPRINT),
        key_path: PathBuf::from(env_or("HARNESS_KEY_PATH", KEY_PATH)),
        resolver_probe: env_or("HARNESS_RESOLVER_PROBE", RESOLVER_PROBE),
        switch_timeout: env_or("HARNESS_SWITCH_TIMEOUT", SWITCH_TIMEOUT_RAW)
            .parse()
            .unwrap_or(2),
        kill_grace: env_or("HARNESS_KILL_GRACE", KILL_GRACE_RAW)
            .parse()
            .unwrap_or(1),
        attempts: env_or("HARNESS_ATTEMPTS", ATTEMPTS_RAW)
            .parse()
            .unwrap_or(2),
        retry_secs: env_or("HARNESS_RETRY_SECS", RETRY_SECS_RAW)
            .parse()
            .unwrap_or(0),
        tool_path: env_or("HARNESS_TOOL_PATH", TOOL_PATH),
    }
}

struct TempGuard {
    gnupg_home: PathBuf,
    result_link: PathBuf,
}

impl Drop for TempGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.gnupg_home);
        let _ = fs::remove_file(&self.result_link);
    }
}

fn parse_dig_status(output: &str) -> Option<&str> {
    for line in output.lines() {
        if let Some((_, tail)) = line.split_once("status: ") {
            let status: String = tail.chars().take_while(char::is_ascii_uppercase).collect();
            if !status.is_empty() {
                return match status.as_str() {
                    "NOERROR" => Some("NOERROR"),
                    "NXDOMAIN" => Some("NXDOMAIN"),
                    _ => Some("OTHER"),
                };
            }
        }
    }
    None
}

fn is_good_signature(status: &str) -> bool {
    matches!(status, "G" | "U")
}

fn parse_signature_output(output: &str) -> Option<(&str, &str)> {
    let mut lines = output.lines();
    let status = lines.next()?.trim();
    let signer = lines.next().unwrap_or("").trim();
    Some((status, signer))
}

fn random_hex_6() -> Result<String, String> {
    let mut bytes = [0u8; 6];
    File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut bytes))
        .map_err(|err| format!("failed to read /dev/urandom: {err}"))?;
    let mut out = String::with_capacity(12);
    for b in bytes {
        let _ = write!(out, "{b:02x}");
    }
    Ok(out)
}

fn cmd(cfg: &Config, program: &str) -> Command {
    let mut c = Command::new(program);
    if !cfg.tool_path.is_empty() {
        c.env("PATH", &cfg.tool_path);
    }
    c
}

fn run_checked(command: &mut Command, context: &str) -> Result<(), String> {
    let status = command
        .status()
        .map_err(|err| format!("{context}: {err}"))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("{context} exited with {status}"))
    }
}

fn run_stdout(command: &mut Command, context: &str) -> Result<String, String> {
    let out = command
        .output()
        .map_err(|err| format!("{context}: {err}"))?;
    if !out.status.success() {
        return Err(format!("{context} exited with {}", out.status));
    }
    String::from_utf8(out.stdout)
        .map(|s| s.trim().to_owned())
        .map_err(|err| format!("{context}: {err}"))
}

fn resolves(cfg: &Config) -> bool {
    let Ok(nonce) = random_hex_6() else {
        return false;
    };
    let probe = format!("{}-{nonce}.{}", cfg.unit, cfg.resolver_probe);
    for _ in 0..cfg.attempts {
        if let Ok(out) = cmd(cfg, "dig")
            .args(["+time=5", "+tries=1", &probe, "A"])
            .output()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            if matches!(parse_dig_status(&text), Some("NOERROR" | "NXDOMAIN")) {
                return true;
            }
        }
        if cfg.retry_secs > 0 {
            thread::sleep(Duration::from_secs(cfg.retry_secs));
        }
    }
    false
}

fn restore(cfg: &Config, before: &Path, reason: &str) -> ! {
    println!("{reason}, returning to {}", before.display());
    match cmd(cfg, "nix-env")
        .args([
            "--profile",
            "/nix/var/nix/profiles/system",
            "--set",
            &before.to_string_lossy(),
        ])
        .status()
    {
        Ok(status) if status.success() => {}
        Ok(status) => eprintln!("rollback nix-env --set exited with {status}"),
        Err(err) => eprintln!("rollback nix-env --set failed: {err}"),
    }
    let switch_bin = before.join("bin").join("switch-to-configuration");
    match cmd(cfg, &switch_bin.to_string_lossy())
        .arg("switch")
        .status()
    {
        Ok(status) if status.success() => {}
        Ok(status) => eprintln!("rollback switch-to-configuration exited with {status}"),
        Err(err) => eprintln!("rollback switch-to-configuration failed: {err}"),
    }
    process::exit(1);
}

fn read_deployed(path: &Path) -> Result<Option<String>, String> {
    let failure = |err| format!("cannot read {}: {err}", path.display());
    match fs::symlink_metadata(path) {
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(failure(err)),
        Ok(meta) if !meta.is_file() => {
            return Err(format!("expected a regular file at {}", path.display()));
        }
        Ok(_) => {}
    }
    let raw = fs::read_to_string(path).map_err(failure)?;
    let rev = raw.strip_suffix('\n').unwrap_or(&raw);
    if !matches!(rev.len(), 40 | 64) || !rev.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err(format!("invalid deployed commit in {}", path.display()));
    }
    Ok(Some(rev.to_owned()))
}

fn write_deployed_atomic(path: &Path, rev: &str) -> std::io::Result<()> {
    let tmp = PathBuf::from(format!("{}.tmp", path.display()));
    if let Ok(meta) = fs::symlink_metadata(&tmp) {
        if meta.file_type().is_symlink() {
            return Err(std::io::Error::other(format!(
                "refusing symlink temp path {}",
                tmp.display()
            )));
        }
        let _ = fs::remove_file(&tmp);
    }
    let result = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&tmp)
        .and_then(|mut file| {
            file.write_all(format!("{rev}\n").as_bytes())?;
            file.sync_all()
        });
    if let Err(err) = result {
        let _ = fs::remove_file(&tmp);
        return Err(err);
    }
    if let Err(err) = fs::rename(&tmp, path) {
        let _ = fs::remove_file(&tmp);
        return Err(err);
    }
    Ok(())
}

fn parse_failed_units(output: &str) -> BTreeSet<String> {
    output
        .lines()
        .filter_map(|line| line.split_whitespace().next())
        .filter(|unit| !unit.is_empty())
        .map(str::to_owned)
        .collect()
}

fn new_failed_units(
    before: &BTreeSet<String>,
    after: &BTreeSet<String>,
    self_unit: &str,
) -> Vec<String> {
    let self_service = format!("{self_unit}.service");
    after
        .iter()
        .filter(|unit| !before.contains(*unit) && **unit != self_service)
        .cloned()
        .collect()
}

fn failed_units(cfg: &Config) -> Option<BTreeSet<String>> {
    let output = cmd(cfg, "systemctl")
        .args([
            "list-units",
            "--failed",
            "--plain",
            "--no-legend",
            "--no-pager",
        ])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    Some(parse_failed_units(&stdout))
}

fn run(cfg: &Config) -> Result<(), String> {
    if cfg.fingerprint.trim().is_empty() {
        return Err("missing expected GPG signing fingerprint".to_owned());
    }
    fs::create_dir_all(&cfg.state_dir)
        .map_err(|err| format!("failed to create {}: {err}", cfg.state_dir.display()))?;
    let repository = cfg.state_dir.join("repository");
    if fs::symlink_metadata(&repository).is_ok_and(|meta| meta.file_type().is_symlink()) {
        return Err(format!(
            "refusing symlink repository path {}",
            repository.display()
        ));
    }
    let deployed = cfg.state_dir.join("deployed");
    let previous = read_deployed(&deployed)?;
    let repo_str = repository.to_string_lossy().into_owned();

    if repository.join(".git").is_dir() {
        run_checked(
            cmd(cfg, "git").args([
                "-C",
                &repo_str,
                "-c",
                "core.hooksPath=/dev/null",
                "-c",
                "core.fsmonitor=false",
                "remote",
                "set-url",
                "origin",
                &cfg.repository,
            ]),
            "git remote set-url",
        )?;
    } else {
        run_checked(
            cmd(cfg, "git").args([
                "-c",
                "core.hooksPath=/dev/null",
                "-c",
                "core.fsmonitor=false",
                "clone",
                "--quiet",
                "--no-checkout",
                &cfg.repository,
                &repo_str,
            ]),
            "git clone",
        )?;
    }

    let refspec = format!("+refs/heads/{0}:refs/remotes/origin/{0}", cfg.branch);
    run_checked(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.fsmonitor=false",
            "fetch",
            "--quiet",
            "--force",
            "origin",
            &refspec,
        ]),
        "git fetch",
    )?;

    let rev = run_stdout(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.fsmonitor=false",
            "rev-parse",
            "--verify",
            &format!("refs/remotes/origin/{}^{{commit}}", cfg.branch),
        ]),
        "git rev-parse",
    )?;

    let gnupg_home = std::env::temp_dir().join(format!(
        "{}-gpg-{}-{}",
        cfg.unit,
        process::id(),
        random_hex_6()?
    ));
    DirBuilder::new()
        .mode(0o700)
        .create(&gnupg_home)
        .map_err(|err| format!("mktemp gnupg: {err}"))?;
    let _guard = TempGuard {
        gnupg_home: gnupg_home.clone(),
        result_link: cfg.state_dir.join("result"),
    };

    run_checked(
        cmd(cfg, "gpg").env("GNUPGHOME", &gnupg_home).args([
            "--batch",
            "--quiet",
            "--import",
            &cfg.key_path.to_string_lossy(),
        ]),
        "gpg import",
    )?;

    let verify_raw = run_stdout(
        cmd(cfg, "git").env("GNUPGHOME", &gnupg_home).args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.fsmonitor=false",
            "log",
            "-1",
            "--format=%G?%n%GP",
            &rev,
        ]),
        "git verify signature",
    )?;
    let (status, signer) = parse_signature_output(&verify_raw)
        .ok_or_else(|| format!("refusing {rev}: unexpected git signature output"))?;

    if !is_good_signature(status) {
        return Err(format!(
            "refusing {rev}: signature status {status}, a good signature is needed"
        ));
    }
    if signer != cfg.fingerprint {
        return Err(format!(
            "refusing {rev}: signed by {signer}, expected {}",
            cfg.fingerprint
        ));
    }

    if let Some(last) = previous.as_deref() {
        if last == rev {
            println!("already on {rev}");
            return Ok(());
        }
        let ancestor = cmd(cfg, "git")
            .args([
                "-C",
                &repo_str,
                "-c",
                "core.hooksPath=/dev/null",
                "-c",
                "core.fsmonitor=false",
                "merge-base",
                "--is-ancestor",
                last,
                &rev,
            ])
            .status()
            .is_ok_and(|s| s.success());
        if !ancestor {
            return Err(format!(
                "refusing {rev}: it does not descend from the deployed {last}"
            ));
        }
    }

    run_checked(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.fsmonitor=false",
            "-c",
            "advice.detachedHead=false",
            "checkout",
            "--quiet",
            "--force",
            "--detach",
            &rev,
        ]),
        "git checkout",
    )?;

    run_checked(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
            "-c",
            "core.fsmonitor=false",
            "clean",
            "-ffdx",
            "--quiet",
        ]),
        "git clean",
    )?;

    let flake_ref = format!("{repo_str}#{}", cfg.host);
    run_checked(
        cmd(cfg, "nixos-rebuild")
            .current_dir(&cfg.state_dir)
            .args(["build", "--flake", &flake_ref]),
        "nixos-rebuild build",
    )?;

    let before = fs::canonicalize(&cfg.current_system)
        .map_err(|err| format!("failed to resolve {}: {err}", cfg.current_system.display()))?;
    let pre_failed = failed_units(cfg).unwrap_or_default();

    let switched = cmd(cfg, "timeout")
        .current_dir(&cfg.state_dir)
        .args([
            &format!("--kill-after={}", cfg.kill_grace),
            &cfg.switch_timeout.to_string(),
            "nixos-rebuild",
            "switch",
            "--flake",
            &flake_ref,
        ])
        .status()
        .is_ok_and(|s| s.success());

    if !switched {
        restore(cfg, &before, &format!("switch to {rev} failed"));
    }

    if !resolves(cfg) {
        restore(
            cfg,
            &before,
            &format!("{rev} switched but the system resolver answers no lookups"),
        );
    }

    match failed_units(cfg) {
        Some(post_failed) => {
            let newly_failed = new_failed_units(&pre_failed, &post_failed, &cfg.unit);
            if !newly_failed.is_empty() {
                restore(
                    cfg,
                    &before,
                    &format!(
                        "{rev} switched but systemd units failed: {}",
                        newly_failed.join(", ")
                    ),
                );
            }
        }
        None => {
            restore(
                cfg,
                &before,
                &format!("{rev} switched but systemd unit health could not be queried"),
            );
        }
    }

    write_deployed_atomic(&deployed, &rev)
        .map_err(|err| format!("failed to write deployed commit: {err}"))?;
    println!("switched to {rev}");
    Ok(())
}

fn main() {
    let cfg = load_config();
    if let Err(err) = run(&cfg) {
        println!("{err}");
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_dig_status_lines() {
        assert_eq!(
            parse_dig_status(";; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 1\n"),
            Some("NXDOMAIN")
        );
        assert_eq!(
            parse_dig_status(";; status: NOERROR, id: 42\n"),
            Some("NOERROR")
        );
        assert_eq!(
            parse_dig_status(";; status: SERVFAIL, id: 1\n"),
            Some("OTHER")
        );
        assert_eq!(parse_dig_status(""), None);
    }

    #[test]
    fn validates_signature_status_codes() {
        assert!(is_good_signature("G"));
        assert!(is_good_signature("U"));
        for bad in ["N", "B", "X", "Y", "R", "E", ""] {
            assert!(!is_good_signature(bad));
        }
        assert_eq!(
            parse_signature_output("G\nABCD1234"),
            Some(("G", "ABCD1234"))
        );
        assert_eq!(parse_signature_output("N\n"), Some(("N", "")));
        assert_eq!(parse_signature_output(""), None);
    }

    #[test]
    fn detects_newly_failed_systemd_units_excluding_self() {
        let before = parse_failed_units("old.service loaded failed failed Old\n");
        let after = parse_failed_units(
            "old.service loaded failed failed Old\n\
             nix-daemon.service loaded failed failed Nix Daemon\n\
             signed-upgrade.service loaded failed failed Signed Upgrade\n",
        );
        assert_eq!(
            new_failed_units(&before, &after, "signed-upgrade"),
            vec!["nix-daemon.service".to_owned()]
        );
    }
}
