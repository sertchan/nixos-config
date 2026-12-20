#![forbid(unsafe_code)]

use std::env;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::fs::{PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process::{self, Command, ExitCode};
use std::thread;
use std::time::Duration;

const HARNESS_BIN: &str = match option_env!("HARNESS_BIN") {
    Some(v) => v,
    None => "signed-upgrade-harness",
};

const BASE_TOOLS: &str = match option_env!("BASE_TOOLS") {
    Some(v) => v,
    None => "",
};

const HOST_NAME: &str = match option_env!("HOST_NAME") {
    Some(v) => v,
    None => "arda-nirvana",
};

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};

const GPG_BIN: &str = match option_env!("GPG_BIN") {
    Some(v) => v,
    None => "gpg",
};

fn run_shim(tool: &str, args: &[String]) -> ! {
    let dir = env::var("HARNESS_TMP").unwrap_or_else(|_| process::exit(2));
    let root = Path::new(&dir);
    let log_path = root.join("log");
    if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(&log_path) {
        if args.is_empty() {
            let _ = writeln!(file, "{tool}");
        } else {
            let _ = writeln!(file, "{tool} {}", args.join(" "));
        }
    }

    match tool {
        "nixos-rebuild" => {
            if args.first().map(String::as_str) == Some("switch") {
                if root.join("fail").exists() {
                    process::exit(1);
                }
                if root.join("hang").exists() {
                    thread::sleep(Duration::from_secs(600));
                }
                let _ = fs::write(root.join("switched"), b"");
            }
            process::exit(0);
        }
        "dig" => {
            if root.join("nodns").exists() {
                println!(";; status: SERVFAIL, id: 1");
            } else {
                println!(";; status: NXDOMAIN, id: 1");
            }
            process::exit(0);
        }
        "systemctl" => {
            if root.join("failedunit").exists() && root.join("switched").exists() {
                println!("nix-daemon.service loaded failed failed Nix Daemon");
            }
            process::exit(0);
        }
        "nix-env" | "switch-to-configuration" => process::exit(0),
        _ => process::exit(2),
    }
}

fn must_run(cmd: &mut Command, label: &str) -> Result<String, String> {
    let out = cmd
        .output()
        .map_err(|err| format!("{label} failed to spawn: {err}"))?;
    if !out.status.success() {
        return Err(format!(
            "{label} failed ({}):\nstdout: {}\nstderr: {}",
            out.status,
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        ));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn path_str(path: &Path) -> Result<&str, String> {
    path.to_str()
        .ok_or_else(|| format!("non-utf8 path {}", path.display()))
}

fn gen_key(gnupg_home: &Path, name: &str) -> Result<String, String> {
    must_run(
        Command::new(GPG_BIN).env("GNUPGHOME", gnupg_home).args([
            "--batch",
            "--quiet",
            "--passphrase",
            "",
            "--quick-gen-key",
            &format!("{name} <{name}@example.invalid>"),
            "ed25519",
            "sign",
            "never",
        ]),
        "gpg quick-gen-key",
    )?;
    let list = must_run(
        Command::new(GPG_BIN).env("GNUPGHOME", gnupg_home).args([
            "--batch",
            "--with-colons",
            "--list-secret-keys",
        ]),
        "gpg list-secret-keys",
    )?;
    for line in list.lines() {
        if line.starts_with("fpr:")
            && let Some(fpr) = line.split(':').nth(9)
            && !fpr.is_empty()
        {
            return Ok(fpr.to_owned());
        }
    }
    Err(format!("missing generated key fingerprint for {name}"))
}

struct Env {
    root: PathBuf,
    work: PathBuf,
    origin: PathBuf,
    state: PathBuf,
    current: PathBuf,
    owner_home: PathBuf,
    stranger_home: PathBuf,
    owner_fpr: String,
    stranger_fpr: String,
    tool_path: String,
}

impl Env {
    fn commit(
        &self,
        msg: &str,
        signing_key: &str,
        gnupg_home: &Path,
        sign_flag: &str,
    ) -> Result<String, String> {
        let mut file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(self.work.join("file"))
            .map_err(|err| format!("open work file: {err}"))?;
        writeln!(file, "{msg}").map_err(|err| format!("write work file: {err}"))?;
        must_run(
            Command::new(GIT_BIN)
                .current_dir(&self.work)
                .args(["add", "file"]),
            "git add",
        )?;
        must_run(
            Command::new(GIT_BIN)
                .current_dir(&self.work)
                .env("GNUPGHOME", gnupg_home)
                .args([
                    "-c",
                    &format!("gpg.program={GPG_BIN}"),
                    "-c",
                    &format!("user.signingkey={signing_key}"),
                    "commit",
                    "--quiet",
                    sign_flag,
                    "-m",
                    msg,
                ]),
            "git commit",
        )?;
        must_run(
            Command::new(GIT_BIN).current_dir(&self.work).args([
                "push",
                "--quiet",
                "--force",
                path_str(&self.origin)?,
                "HEAD:main",
            ]),
            "git push",
        )?;
        Ok(must_run(
            Command::new(GIT_BIN)
                .current_dir(&self.work)
                .args(["rev-parse", "HEAD"]),
            "git rev-parse",
        )?
        .trim()
        .to_owned())
    }

    fn run_upgrade(&self) -> Result<(bool, String), String> {
        let out = Command::new(HARNESS_BIN)
            .env("HARNESS_TMP", &self.root)
            .env("HARNESS_STATE_DIR", &self.state)
            .env("HARNESS_CURRENT_SYSTEM", &self.current)
            .env(
                "HARNESS_REPOSITORY",
                format!("file://{}", self.origin.display()),
            )
            .env("HARNESS_BRANCH", "main")
            .env("HARNESS_HOST", HOST_NAME)
            .env("HARNESS_FINGERPRINT", &self.owner_fpr)
            .env("HARNESS_KEY_PATH", self.root.join("owner.asc"))
            .env("HARNESS_RESOLVER_PROBE", "example.com")
            .env("HARNESS_SWITCH_TIMEOUT", "2")
            .env("HARNESS_KILL_GRACE", "1")
            .env("HARNESS_ATTEMPTS", "2")
            .env("HARNESS_RETRY_SECS", "0")
            .env("HARNESS_TOOL_PATH", &self.tool_path)
            .output()
            .map_err(|err| format!("run harness: {err}"))?;
        let mut combined = String::from_utf8_lossy(&out.stdout).into_owned();
        combined.push_str(&String::from_utf8_lossy(&out.stderr));
        Ok((out.status.success(), combined))
    }

    fn deployed(&self) -> String {
        fs::read_to_string(self.state.join("deployed"))
            .unwrap_or_default()
            .trim()
            .to_owned()
    }

    fn log(&self) -> String {
        fs::read_to_string(self.root.join("log")).unwrap_or_default()
    }

    fn clear_log(&self) {
        let _ = fs::remove_file(self.root.join("log"));
    }

    fn assert_rollback(&self, desc: &str) -> Result<(), String> {
        let log = self.log();
        let expected_set = format!(
            "nix-env --profile /nix/var/nix/profiles/system --set {}",
            self.current.display()
        );
        if !log.contains(&expected_set) || !log.contains("switch-to-configuration switch") {
            return Err(format!("FAIL {desc}:\n{log}"));
        }
        println!("PASS {desc}");
        Ok(())
    }
}

fn expect_eq<T: PartialEq + std::fmt::Display>(
    want: &T,
    got: &T,
    desc: &str,
    details: &str,
) -> Result<(), String> {
    if want != got {
        return Err(format!("FAIL {desc}: wanted {want}, got {got}\n{details}"));
    }
    println!("PASS {desc}");
    Ok(())
}

fn run_suite() -> Result<(), String> {
    let tmp = env::var("TMPDIR").unwrap_or_else(|_| "/tmp".to_owned());
    let root = PathBuf::from(&tmp).join("harness");
    let fake = root.join("fake");
    let state = root.join("state");
    let current = root.join("current");
    let current_bin = current.join("bin");
    let owner_home = root.join("owner");
    let stranger_home = root.join("stranger");
    let origin = root.join("origin.git");
    let work = root.join("work");

    for dir in [&fake, &state, &current_bin, &owner_home, &stranger_home] {
        fs::create_dir_all(dir).map_err(|err| format!("mkdir {}: {err}", dir.display()))?;
    }
    fs::set_permissions(&owner_home, fs::Permissions::from_mode(0o700))
        .map_err(|err| format!("chmod owner: {err}"))?;
    fs::set_permissions(&stranger_home, fs::Permissions::from_mode(0o700))
        .map_err(|err| format!("chmod stranger: {err}"))?;

    let self_exe = env::current_exe().map_err(|err| format!("current_exe: {err}"))?;
    for tool in ["nixos-rebuild", "nix-env", "dig", "systemctl"] {
        symlink(&self_exe, fake.join(tool)).map_err(|err| format!("symlink {tool}: {err}"))?;
    }
    symlink(&self_exe, current_bin.join("switch-to-configuration"))
        .map_err(|err| format!("symlink switch-to-configuration: {err}"))?;

    let owner_fpr = gen_key(&owner_home, "owner")?;
    let stranger_fpr = gen_key(&stranger_home, "stranger")?;
    let exported = must_run(
        Command::new(GPG_BIN)
            .env("GNUPGHOME", &owner_home)
            .args(["--batch", "--armor", "--export", &owner_fpr]),
        "gpg export",
    )?;
    fs::write(root.join("owner.asc"), exported).map_err(|err| format!("write owner.asc: {err}"))?;

    must_run(
        Command::new(GIT_BIN).args(["init", "--quiet", "--bare", path_str(&origin)?]),
        "git init bare",
    )?;
    must_run(
        Command::new(GIT_BIN).args(["init", "--quiet", "-b", "main", path_str(&work)?]),
        "git init work",
    )?;
    must_run(
        Command::new(GIT_BIN)
            .current_dir(&work)
            .args(["config", "user.name", "owner"]),
        "git config name",
    )?;
    must_run(
        Command::new(GIT_BIN).current_dir(&work).args([
            "config",
            "user.email",
            "owner@example.invalid",
        ]),
        "git config email",
    )?;

    let tool_path = format!("{}:{BASE_TOOLS}", fake.display());
    let suite = Env {
        root,
        work,
        origin,
        state,
        current,
        owner_home,
        stranger_home,
        owner_fpr,
        stranger_fpr,
        tool_path,
    };

    let first = suite.commit("one", &suite.owner_fpr, &suite.owner_home, "-S")?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&true, &ok, "a head signed by the owner switches", &out)?;
    expect_eq(
        &first,
        &suite.deployed(),
        "the deployed commit is recorded",
        &out,
    )?;

    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &true,
        &ok,
        "the same deployed head succeeds without switching again",
        &out,
    )?;
    let switches = suite
        .log()
        .lines()
        .filter(|l| l.contains("nixos-rebuild switch"))
        .count();
    expect_eq(
        &1,
        &switches,
        "the same deployed head skips nixos-rebuild switch",
        &out,
    )?;

    let deployed = suite.state.join("deployed");
    let before = suite.log();
    for invalid in [b"".as_slice(), b"HEAD", b"\xff", b"1234\n5678"] {
        fs::write(&deployed, invalid).map_err(|err| err.to_string())?;
        let (ok, out) = suite.run_upgrade()?;
        expect_eq(
            &false,
            &ok,
            "invalid deployment state stops the upgrade",
            &out,
        )?;
    }
    fs::remove_file(&deployed).map_err(|err| err.to_string())?;
    symlink("missing", &deployed).map_err(|err| err.to_string())?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &false,
        &ok,
        "a dangling deployment symlink is refused",
        &out,
    )?;
    fs::remove_file(&deployed).map_err(|err| err.to_string())?;
    fs::create_dir(&deployed).map_err(|err| err.to_string())?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&false, &ok, "a deployment directory is refused", &out)?;
    expect_eq(
        &before,
        &suite.log(),
        "invalid state never reaches the builder",
        &out,
    )?;
    fs::remove_dir(&deployed).map_err(|err| err.to_string())?;
    fs::write(&deployed, format!("{first}\n")).map_err(|err| err.to_string())?;

    suite.commit("two", &suite.owner_fpr, &suite.owner_home, "--no-gpg-sign")?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&false, &ok, "an unsigned head is refused", &out)?;

    suite.commit("three", &suite.stranger_fpr, &suite.stranger_home, "-S")?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&false, &ok, "a head signed by another key is refused", &out)?;

    must_run(
        Command::new(GIT_BIN)
            .current_dir(&suite.work)
            .args(["reset", "--quiet", "--hard", &first]),
        "git reset first",
    )?;
    let second = suite.commit("four", &suite.owner_fpr, &suite.owner_home, "-S")?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&true, &ok, "the next signed head switches", &out)?;

    must_run(
        Command::new(GIT_BIN).current_dir(&suite.work).args([
            "push",
            "--quiet",
            "--force",
            path_str(&suite.origin)?,
            &format!("{first}:main"),
        ]),
        "git force-push downgrade",
    )?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&false, &ok, "an older signed head is refused", &out)?;

    must_run(
        Command::new(GIT_BIN)
            .current_dir(&suite.work)
            .args(["reset", "--quiet", "--hard", &second]),
        "git reset second",
    )?;
    suite.commit("five", &suite.owner_fpr, &suite.owner_home, "-S")?;
    fs::write(suite.root.join("fail"), b"").map_err(|err| format!("write fail flag: {err}"))?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(&false, &ok, "a failed switch exits nonzero", &out)?;
    expect_eq(
        &second,
        &suite.deployed(),
        "a failed switch keeps the deployed commit",
        &out,
    )?;
    suite.assert_rollback("a failed switch returns to the previous system")?;
    fs::remove_file(suite.root.join("fail")).map_err(|err| format!("rm fail flag: {err}"))?;
    suite.clear_log();

    suite.commit("six", &suite.owner_fpr, &suite.owner_home, "-S")?;
    fs::write(suite.root.join("hang"), b"").map_err(|err| format!("write hang flag: {err}"))?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &false,
        &ok,
        "a switch that hangs is stopped and exits nonzero",
        &out,
    )?;
    expect_eq(
        &second,
        &suite.deployed(),
        "a hung switch keeps the deployed commit",
        &out,
    )?;
    suite.assert_rollback("a hung switch returns to the previous system")?;
    fs::remove_file(suite.root.join("hang")).map_err(|err| format!("rm hang flag: {err}"))?;
    suite.clear_log();

    fs::write(suite.root.join("nodns"), b"").map_err(|err| format!("write nodns flag: {err}"))?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &false,
        &ok,
        "a switch that leaves the resolver dead exits nonzero",
        &out,
    )?;
    expect_eq(
        &second,
        &suite.deployed(),
        "a dead resolver keeps the deployed commit",
        &out,
    )?;
    let dig_count = suite
        .log()
        .lines()
        .filter(|l| l.starts_with("dig "))
        .count();
    expect_eq(
        &2,
        &dig_count,
        "a dead resolver is probed the configured number of times",
        &out,
    )?;
    suite.assert_rollback("a dead resolver returns to the previous system")?;
    fs::remove_file(suite.root.join("nodns")).map_err(|err| format!("rm nodns flag: {err}"))?;
    let _ = fs::remove_file(suite.root.join("switched"));
    suite.clear_log();

    fs::write(suite.root.join("failedunit"), b"")
        .map_err(|err| format!("write failedunit flag: {err}"))?;
    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &false,
        &ok,
        "a switch that causes a systemd unit to fail exits nonzero",
        &out,
    )?;
    expect_eq(
        &second,
        &suite.deployed(),
        "a failed systemd unit keeps the deployed commit",
        &out,
    )?;
    suite.assert_rollback("a failed systemd unit returns to the previous system")?;
    fs::remove_file(suite.root.join("failedunit"))
        .map_err(|err| format!("rm failedunit flag: {err}"))?;
    let _ = fs::remove_file(suite.root.join("switched"));
    suite.clear_log();

    let (ok, out) = suite.run_upgrade()?;
    expect_eq(
        &true,
        &ok,
        "the same head switches once the resolver answers",
        &out,
    )?;
    let dig_count = suite
        .log()
        .lines()
        .filter(|l| l.starts_with("dig "))
        .count();
    expect_eq(&1, &dig_count, "a live resolver is probed once", &out)?;
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().collect();
    let invoked = Path::new(&args[0])
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("");
    if matches!(
        invoked,
        "nixos-rebuild" | "nix-env" | "dig" | "systemctl" | "switch-to-configuration"
    ) {
        run_shim(invoked, &args[1..]);
    }
    match run_suite() {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("{err}");
            ExitCode::FAILURE
        }
    }
}
