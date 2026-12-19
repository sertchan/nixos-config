#![forbid(unsafe_code)]

use std::collections::HashSet;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{self, Command};

const SING_BOX_BIN: &str = match option_env!("SING_BOX_BIN") {
    Some(v) => v,
    None => "sing-box",
};

const SECRET_DIR: &str = match option_env!("REALITY_SECRET_DIR") {
    Some(v) => v,
    None => "/var/lib/sing-box/reality",
};

const CLIENTS_RAW: &str = match option_env!("REALITY_CLIENTS") {
    Some(v) => v,
    None => "",
};

fn is_valid_client_name(name: &str) -> bool {
    !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\\', '\0'])
}

fn non_empty_file(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|meta| meta.is_file() && meta.len() > 0)
}

fn write_secret_atomic(path: &Path, content: &str) -> std::io::Result<()> {
    let staged = PathBuf::from(format!("{}.new", path.display()));
    if let Ok(meta) = fs::symlink_metadata(&staged) {
        if meta.file_type().is_symlink() {
            return Err(std::io::Error::other(format!(
                "refusing symlink staging path {}",
                staged.display()
            )));
        }
        let _ = fs::remove_file(&staged);
    }
    let result = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&staged)
        .and_then(|mut file| {
            file.write_all(content.as_bytes())?;
            file.sync_all()
        });
    if let Err(err) = result {
        let _ = fs::remove_file(&staged);
        return Err(err);
    }
    if let Err(err) = fs::rename(&staged, path) {
        let _ = fs::remove_file(&staged);
        return Err(err);
    }
    Ok(())
}

fn parse_keypair(output: &str) -> Option<(String, String)> {
    let mut private_key = None;
    let mut public_key = None;
    for line in output.lines() {
        if let Some(rest) = line.strip_prefix("PrivateKey: ") {
            let trimmed = rest.trim();
            if !trimmed.is_empty() {
                private_key = Some(format!("{trimmed}\n"));
            }
        } else if let Some(rest) = line.strip_prefix("PublicKey: ") {
            let trimmed = rest.trim();
            if !trimmed.is_empty() {
                public_key = Some(format!("{trimmed}\n"));
            }
        }
    }
    Some((private_key?, public_key?))
}

fn run_sing_box(args: &[&str]) -> std::io::Result<String> {
    let out = Command::new(SING_BOX_BIN).args(args).output()?;
    if !out.status.success() {
        return Err(std::io::Error::other(format!(
            "sing-box {} exited with {}",
            args.join(" "),
            out.status
        )));
    }
    String::from_utf8(out.stdout).map_err(|err| std::io::Error::other(err.to_string()))
}

fn reconcile_users(
    users_dir: &Path,
    clients: &[String],
    mut make_uuid: impl FnMut() -> std::io::Result<String>,
) -> std::io::Result<()> {
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(users_dir)?;
    fs::set_permissions(users_dir, fs::Permissions::from_mode(0o700))?;

    for name in clients {
        if !is_valid_client_name(name) {
            return Err(std::io::Error::other(format!(
                "invalid Reality client name: {name}"
            )));
        }
    }

    let wanted: HashSet<&str> = clients.iter().map(String::as_str).collect();
    for name in clients {
        let path = users_dir.join(name);
        if non_empty_file(&path) {
            continue;
        }
        let uuid = make_uuid()?;
        write_secret_atomic(&path, &uuid)?;
    }

    for entry in fs::read_dir(users_dir)?.flatten() {
        let path = entry.path();
        let keep = entry
            .file_name()
            .to_str()
            .is_some_and(|name| wanted.contains(name));
        if !keep {
            let _ = fs::remove_file(&path);
        }
    }
    Ok(())
}

fn main() {
    let dir = PathBuf::from(SECRET_DIR);
    let users_dir = dir.join("users");

    if let Err(err) = DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&users_dir)
    {
        eprintln!("failed to create {}: {err}", users_dir.display());
        process::exit(1);
    }
    let _ = fs::set_permissions(&dir, fs::Permissions::from_mode(0o700));
    let _ = fs::set_permissions(&users_dir, fs::Permissions::from_mode(0o700));

    let private_path = dir.join("private_key");
    let public_path = dir.join("public_key");
    if !non_empty_file(&private_path) || !non_empty_file(&public_path) {
        let out = match run_sing_box(&["generate", "reality-keypair"]) {
            Ok(text) => text,
            Err(err) => {
                eprintln!("{err}");
                process::exit(1);
            }
        };
        let Some((priv_key, pub_key)) = parse_keypair(&out) else {
            eprintln!("unexpected sing-box reality-keypair output");
            process::exit(1);
        };
        if let Err(err) = write_secret_atomic(&private_path, &priv_key)
            .and_then(|()| write_secret_atomic(&public_path, &pub_key))
        {
            eprintln!("failed to write keypair: {err}");
            process::exit(1);
        }
    }

    let short_id_path = dir.join("short_id");
    if !non_empty_file(&short_id_path) {
        let out = match run_sing_box(&["generate", "rand", "--hex", "8"]) {
            Ok(text) => text,
            Err(err) => {
                eprintln!("{err}");
                process::exit(1);
            }
        };
        if let Err(err) = write_secret_atomic(&short_id_path, &out) {
            eprintln!("failed to write short_id: {err}");
            process::exit(1);
        }
    }

    let clients: Vec<String> = CLIENTS_RAW
        .lines()
        .filter(|line| !line.is_empty())
        .map(str::to_owned)
        .collect();

    if let Err(err) = reconcile_users(&users_dir, &clients, || run_sing_box(&["generate", "uuid"]))
    {
        eprintln!("failed to reconcile client UUIDs: {err}");
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_sing_box_reality_keypair() {
        let sample = "PrivateKey: abc123\nPublicKey: def456\n";
        assert_eq!(
            parse_keypair(sample),
            Some(("abc123\n".to_owned(), "def456\n".to_owned()))
        );
        assert_eq!(parse_keypair("PrivateKey: only\n"), None);
    }

    #[test]
    fn reconcile_users_keeps_existing_creates_missing_and_prunes_removed() {
        let dir = std::env::temp_dir().join(format!("reality-keys-test-{}", process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();

        fs::write(dir.join("alice"), "existing-uuid\n").unwrap();
        fs::write(dir.join("stale"), "old-uuid\n").unwrap();

        let clients = vec!["alice".to_owned(), "bob".to_owned()];
        let mut generated = 0usize;
        reconcile_users(&dir, &clients, || {
            generated += 1;
            Ok(format!("new-uuid-{generated}\n"))
        })
        .unwrap();

        assert_eq!(generated, 1);
        assert_eq!(
            fs::read_to_string(dir.join("alice")).unwrap(),
            "existing-uuid\n"
        );
        assert_eq!(fs::read_to_string(dir.join("bob")).unwrap(), "new-uuid-1\n");
        assert!(!dir.join("stale").exists());
        assert!(reconcile_users(&dir, &["../escape".to_owned()], || Ok("x\n".to_owned())).is_err());

        let _ = fs::remove_dir_all(&dir);
    }
}
