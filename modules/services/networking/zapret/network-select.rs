#![forbid(unsafe_code)]

use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::{symlink, MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{self, Command};

const IP_BIN: &str = match option_env!("IP_BIN") {
    Some(v) => v,
    None => "ip",
};

const NMCLI_BIN: &str = match option_env!("NMCLI_BIN") {
    Some(v) => v,
    None => "nmcli",
};

const STATE_DIR: &str = match option_env!("ZAPRET_STATE_DIR") {
    Some(v) => v,
    None => "/var/lib/zapret",
};

const NETWORKS_DIR: &str = match option_env!("ZAPRET_NETWORKS_DIR") {
    Some(v) => v,
    None => "/var/lib/zapret/networks",
};

const CURRENT_DIR: &str = match option_env!("ZAPRET_CURRENT_DIR") {
    Some(v) => v,
    None => "/var/lib/zapret/current",
};

const OFFLINE_NETWORK: &str = match option_env!("ZAPRET_OFFLINE_NETWORK") {
    Some(v) => v,
    None => "_offline",
};

const INDEX_FILE: &str = match option_env!("ZAPRET_ADDED_INDEX") {
    Some(v) => v,
    None => "added.tsv",
};

const NAME_FILE: &str = match option_env!("ZAPRET_NAME_FILE") {
    Some(v) => v,
    None => "name",
};

const HOSTLISTS_RAW: &str = match option_env!("ZAPRET_HOSTLISTS") {
    Some(v) => v,
    None => "",
};

fn parse_route_dev(output: &str) -> Option<String> {
    let mut tokens = output.split_whitespace();
    while let Some(tok) = tokens.next() {
        if tok == "dev" {
            return tokens.next().map(str::to_owned);
        }
    }
    None
}

fn parse_nmcli_uuid(output: &str, device: &str) -> Option<String> {
    for line in output.lines() {
        let Some((uuid, dev)) = line.split_once(':') else {
            continue;
        };
        if dev == device && is_uuid(uuid) {
            return Some(uuid.to_owned());
        }
    }
    None
}

fn is_uuid(value: &str) -> bool {
    !value.is_empty() && value.bytes().all(|b| b.is_ascii_hexdigit() || b == b'-')
}

fn parse_connection_title(output: &str) -> Option<String> {
    let line = output.lines().next()?;
    let (_, title) = line.split_once(':')?;
    if title.is_empty() {
        None
    } else {
        Some(title.to_owned())
    }
}

fn sanitize_label(raw: &str) -> String {
    raw.chars()
        .take(48)
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-') {
                c
            } else {
                '_'
            }
        })
        .collect()
}

fn detect_active_device() -> Option<String> {
    for probe in ["192.0.2.1", "2001:db8::1"] {
        let Ok(out) = Command::new(IP_BIN).args(["route", "get", probe]).output() else {
            continue;
        };
        if !out.status.success() {
            continue;
        }
        let text = String::from_utf8_lossy(&out.stdout);
        if let Some(dev) = parse_route_dev(&text) {
            return Some(dev);
        }
    }
    None
}

fn detect_network() -> (String, String) {
    let Some(device) = detect_active_device() else {
        return (OFFLINE_NETWORK.to_owned(), OFFLINE_NETWORK.to_owned());
    };

    let Ok(active_out) = Command::new(NMCLI_BIN)
        .args(["-t", "-f", "UUID,DEVICE", "connection", "show", "--active"])
        .output()
    else {
        return (OFFLINE_NETWORK.to_owned(), OFFLINE_NETWORK.to_owned());
    };
    if !active_out.status.success() {
        return (OFFLINE_NETWORK.to_owned(), OFFLINE_NETWORK.to_owned());
    }

    let active_text = String::from_utf8_lossy(&active_out.stdout);
    let Some(uuid) = parse_nmcli_uuid(&active_text, &device) else {
        return (OFFLINE_NETWORK.to_owned(), OFFLINE_NETWORK.to_owned());
    };

    let title = Command::new(NMCLI_BIN)
        .args(["-t", "-f", "connection.id", "connection", "show", &uuid])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| parse_connection_title(&String::from_utf8_lossy(&out.stdout)))
        .unwrap_or_else(|| uuid.clone());

    (uuid, sanitize_label(&title))
}

fn prepare_folder(
    networks_dir: &Path,
    current_dir: &Path,
    netid: &str,
    label: &str,
    hostlists: &[String],
    index_file: &str,
    name_file: &str,
) -> std::io::Result<()> {
    let folder = networks_dir.join(netid);
    fs::create_dir_all(&folder)?;

    for entry in hostlists
        .iter()
        .map(String::as_str)
        .chain(["debug.log", index_file])
    {
        let path = folder.join(entry);
        if !path.exists() {
            OpenOptions::new()
                .write(true)
                .create(true)
                .truncate(false)
                .mode(0o600)
                .open(&path)?;
        }
    }

    let name_path = folder.join(name_file);
    OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&name_path)?
        .write_all(format!("{label}\n").as_bytes())?;

    fs::set_permissions(&folder, fs::Permissions::from_mode(0o700))?;
    for entry in fs::read_dir(&folder)?.flatten() {
        if entry.file_type().is_ok_and(|ft| ft.is_file()) {
            let _ = fs::set_permissions(entry.path(), fs::Permissions::from_mode(0o600));
        }
    }

    let staged = PathBuf::from(format!("{}.staged", current_dir.display()));
    let _ = fs::remove_file(&staged);
    symlink(format!("networks/{netid}"), &staged)?;
    fs::rename(&staged, current_dir)?;
    Ok(())
}

fn main() {
    let state_dir = PathBuf::from(STATE_DIR);
    if let (Ok(self_meta), Ok(dir_meta)) = (fs::metadata("/proc/self"), fs::metadata(&state_dir)) {
        if self_meta.uid() != dir_meta.uid() {
            eprintln!(
                "zapret state belongs to uid {}, start this through its systemd unit",
                dir_meta.uid()
            );
            process::exit(1);
        }
    }

    let lock_path = state_dir.join(".lock");
    let lock_file = match OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .open(&lock_path)
    {
        Ok(file) => file,
        Err(err) => {
            eprintln!("failed to open lock file {}: {err}", lock_path.display());
            process::exit(1);
        }
    };
    if let Err(err) = lock_file.lock() {
        eprintln!("failed to acquire lock: {err}");
        process::exit(1);
    }

    let (netid, label) = detect_network();
    let hostlists: Vec<String> = HOSTLISTS_RAW
        .lines()
        .filter(|line| !line.is_empty())
        .map(str::to_owned)
        .collect();

    if let Err(err) = prepare_folder(
        Path::new(NETWORKS_DIR),
        Path::new(CURRENT_DIR),
        &netid,
        &label,
        &hostlists,
        INDEX_FILE,
        NAME_FILE,
    ) {
        eprintln!("zapret network selection failed: {err}");
        process::exit(1);
    }

    println!("zapret network {label} ({netid})");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_ip_route_and_nmcli_output() {
        assert_eq!(
            parse_route_dev("192.0.2.1 via 192.168.1.1 dev wlp0s20f3 src 192.168.1.42 uid 0"),
            Some("wlp0s20f3".to_owned())
        );
        assert_eq!(
            parse_nmcli_uuid("aa11-bb22:enp6s0\n1234abcd-5678:wlp0s20f3\n", "wlp0s20f3"),
            Some("1234abcd-5678".to_owned())
        );
        assert_eq!(parse_nmcli_uuid("bad/id:wlp0s20f3\n", "wlp0s20f3"), None);
        assert_eq!(
            parse_connection_title("connection.id:My Home:5G\n"),
            Some("My Home:5G".to_owned())
        );
        assert_eq!(sanitize_label("My Home:5G!"), "My_Home_5G_");
    }

    #[test]
    fn prepare_folder_creates_private_files_and_atomic_symlink() {
        let root = std::env::temp_dir().join(format!("zapret-select-test-{}", process::id()));
        let _ = fs::remove_dir_all(&root);
        let networks = root.join("networks");
        let current = root.join("current");
        fs::create_dir_all(&networks).unwrap();

        let lists = vec!["https-ipv4.txt".to_owned()];
        prepare_folder(
            &networks,
            &current,
            "abcd-1234",
            "Home_WiFi",
            &lists,
            "added.tsv",
            "name",
        )
        .unwrap();

        let folder = networks.join("abcd-1234");
        assert!(folder.join("https-ipv4.txt").is_file());
        assert!(folder.join("debug.log").is_file());
        assert!(folder.join("added.tsv").is_file());
        assert_eq!(
            fs::read_to_string(folder.join("name")).unwrap(),
            "Home_WiFi\n"
        );
        assert_eq!(
            fs::read_link(&current).unwrap(),
            PathBuf::from("networks/abcd-1234")
        );

        let _ = fs::remove_dir_all(&root);
    }
}
