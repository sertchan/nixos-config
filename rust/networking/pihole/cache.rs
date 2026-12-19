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
    let result = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&staged)
        .and_then(|mut file| file.write_all(data));
    if let Err(err) = result {
        let _ = fs::remove_file(&staged);
        return Err(err);
    }
    fs::rename(&staged, dst)
}

fn save_cache(dst: &Path) -> std::io::Result<()> {
    let out = Command::new(UNBOUND_CONTROL_BIN)
        .args(["-c", UNBOUND_CONFIG, "dump_cache"])
        .output()?;
    if !out.status.success() {
        return Err(std::io::Error::other(format!(
            "unbound-control dump_cache exited with {}",
            out.status
        )));
    }
    save_bytes_atomic(dst, &out.stdout)
}

fn load_cache(src: &Path) -> std::io::Result<()> {
    let meta = match fs::metadata(src) {
        Ok(m) if m.is_file() && m.len() > 0 => m,
        _ => return Ok(()),
    };
    let _ = meta;
    let file = File::open(src)?;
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
