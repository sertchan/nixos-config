#![forbid(unsafe_code)]

use std::env;
use std::fs::{self, File, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::process::{self, Command, Stdio};

const UNBOUND_CONTROL_BIN: &str = match option_env!("UNBOUND_CONTROL_BIN") {
    Some(v) => v,
    None => "unbound-control",
};

const UNBOUND_CONFIG: &str = match option_env!("UNBOUND_CONFIG") {
    Some(v) => v,
    None => "/etc/unbound/unbound.conf",
};

const CACHE_DUMP: &str = match option_env!("UNBOUND_CACHE_DUMP") {
    Some(v) => v,
    None => "/var/lib/unbound/cache.dump",
};

fn save_bytes_atomic(dst: &Path, data: &[u8]) -> std::io::Result<()> {
    if data.is_empty() {
        return Ok(());
    }
    let staged = PathBuf::from(format!("{}.new", dst.display()));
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
            file.write_all(data)?;
            file.sync_all()
        });
    if let Err(err) = result {
        let _ = fs::remove_file(&staged);
        return Err(err);
    }
    if let Err(err) = fs::rename(&staged, dst) {
        let _ = fs::remove_file(&staged);
        return Err(err);
    }
    Ok(())
}

fn save_cache(dst: &Path) -> std::io::Result<()> {
    let out = Command::new(UNBOUND_CONTROL_BIN)
        .args(["-c", UNBOUND_CONFIG, "dump_cache"])
        .output()?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(std::io::Error::other(format!(
            "unbound-control dump_cache exited with {}: {}",
            out.status,
            stderr.trim()
        )));
    }
    save_bytes_atomic(dst, &out.stdout)
}

fn load_cache(src: &Path) -> std::io::Result<()> {
    let file = match File::open(src) {
        Ok(file) => file,
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => return Ok(()),
        Err(err) => return Err(err),
    };
    let meta = file.metadata()?;
    if !meta.is_file() || meta.len() == 0 {
        return Ok(());
    }
    let status = Command::new(UNBOUND_CONTROL_BIN)
        .args(["-c", UNBOUND_CONFIG, "load_cache"])
        .stdin(Stdio::from(file))
        .status()?;
    if !status.success() {
        return Err(std::io::Error::other(format!(
            "unbound-control load_cache exited with {status}"
        )));
    }
    Ok(())
}

fn main() {
    let dump = Path::new(CACHE_DUMP);
    let result = match env::args().nth(1).as_deref() {
        Some("save") => save_cache(dump),
        Some("load") => load_cache(dump),
        _ => {
            eprintln!("usage: unbound-cache <save|load>");
            process::exit(2);
        }
    };
    if let Err(err) = result {
        eprintln!("{err}");
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn save_bytes_atomic_skips_empty_and_writes_nonempty() {
        let dir = std::env::temp_dir().join(format!("unbound-cache-test-{}", process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let dst = dir.join("cache.dump");

        save_bytes_atomic(&dst, b"").unwrap();
        assert!(!dst.exists());

        save_bytes_atomic(&dst, b"START_RRSET_CACHE\n").unwrap();
        assert_eq!(fs::read(&dst).unwrap(), b"START_RRSET_CACHE\n");

        save_bytes_atomic(&dst, b"").unwrap();
        assert_eq!(fs::read(&dst).unwrap(), b"START_RRSET_CACHE\n");

        let _ = fs::remove_dir_all(&dir);
    }
}
