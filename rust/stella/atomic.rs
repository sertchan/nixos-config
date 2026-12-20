use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::OpenOptionsExt;
use std::path::Path;

pub(super) fn write_atomic(tmp: &Path, dst: &Path, data: &[u8]) {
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
