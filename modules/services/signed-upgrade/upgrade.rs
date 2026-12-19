#![forbid(unsafe_code)]

use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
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
            let status: String = tail
                .chars()
                .take_while(|c| c.is_ascii_uppercase())
                .collect();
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

fn random_hex_6() -> String {
    let mut bytes = [0u8; 6];
    let _ = File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut bytes));
    let mut out = String::with_capacity(12);
    for b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    out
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
    let probe = format!("{}-{}.{}", cfg.unit, random_hex_6(), cfg.resolver_probe);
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
    let _ = cmd(cfg, "nix-env")
        .args([
            "--profile",
            "/nix/var/nix/profiles/system",
            "--set",
            &before.to_string_lossy(),
        ])
        .status();
    let switch_bin = before.join("bin").join("switch-to-configuration");
    let _ = cmd(cfg, &switch_bin.to_string_lossy())
        .arg("switch")
        .status();
    process::exit(1);
}

fn write_deployed_atomic(path: &Path, rev: &str) -> std::io::Result<()> {
    let tmp = PathBuf::from(format!("{}.tmp", path.display()));
    let result = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&tmp)
        .and_then(|mut file| file.write_all(format!("{rev}\n").as_bytes()));
    if let Err(err) = result {
        let _ = fs::remove_file(&tmp);
        return Err(err);
    }
    fs::rename(&tmp, path)
}

fn run(cfg: &Config) -> Result<(), String> {
    fs::create_dir_all(&cfg.state_dir)
        .map_err(|err| format!("failed to create {}: {err}", cfg.state_dir.display()))?;
    let repository = cfg.state_dir.join("repository");
    let deployed = cfg.state_dir.join("deployed");
    let repo_str = repository.to_string_lossy().into_owned();

    if !repository.join(".git").is_dir() {
        run_checked(
            cmd(cfg, "git").args([
                "-c",
                "core.hooksPath=/dev/null",
                "clone",
                "--quiet",
                "--no-checkout",
                &cfg.repository,
                &repo_str,
            ]),
            "git clone",
        )?;
    } else {
        run_checked(
            cmd(cfg, "git").args([
                "-C",
                &repo_str,
                "remote",
                "set-url",
                "origin",
                &cfg.repository,
            ]),
            "git remote set-url",
        )?;
    }

    let refspec = format!("+refs/heads/{0}:refs/remotes/origin/{0}", cfg.branch);
    run_checked(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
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
        random_hex_6()
    ));
    fs::create_dir_all(&gnupg_home).map_err(|err| format!("mktemp gnupg: {err}"))?;
    fs::set_permissions(&gnupg_home, fs::Permissions::from_mode(0o700))
        .map_err(|err| format!("chmod gnupg: {err}"))?;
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

    let status = run_stdout(
        cmd(cfg, "git").env("GNUPGHOME", &gnupg_home).args([
            "-C",
            &repo_str,
            "log",
            "-1",
            "--format=%G?",
            &rev,
        ]),
        "git verify status",
    )?;
    let signer = run_stdout(
        cmd(cfg, "git").env("GNUPGHOME", &gnupg_home).args([
            "-C",
            &repo_str,
            "log",
            "-1",
            "--format=%GP",
            &rev,
        ]),
        "git verify signer",
    )?;

    if !is_good_signature(&status) {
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

    if let Ok(last_raw) = fs::read_to_string(&deployed) {
        let last = last_raw.trim();
        if !last.is_empty() {
            if last == rev {
                println!("already on {rev}");
                return Ok(());
            }
            let ancestor = cmd(cfg, "git")
                .args(["-C", &repo_str, "merge-base", "--is-ancestor", last, &rev])
                .status()
                .is_ok_and(|s| s.success());
            if !ancestor {
                return Err(format!(
                    "refusing {rev}: it does not descend from the deployed {last}"
                ));
            }
        }
    }

    run_checked(
        cmd(cfg, "git").args([
            "-C",
            &repo_str,
            "-c",
            "core.hooksPath=/dev/null",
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
    }
}
