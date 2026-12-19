#![forbid(unsafe_code)]

use std::collections::{HashMap, HashSet};
use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::os::unix::fs::{MetadataExt, OpenOptionsExt, PermissionsExt, symlink};
use std::path::{Path, PathBuf};
use std::process;
use std::time::{SystemTime, UNIX_EPOCH};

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

const ACTIVITY_DIR: &str = match option_env!("ZAPRET_ACTIVITY_DIR") {
    Some(v) => v,
    None => "/var/lib/zapret/by-activity",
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

const RETENTION_DAYS_RAW: &str = match option_env!("ZAPRET_RETENTION_DAYS") {
    Some(v) => v,
    None => "30",
};

const IDLE_DAYS_RAW: &str = match option_env!("ZAPRET_IDLE_DAYS") {
    Some(v) => v,
    None => "90",
};

struct Config {
    networks_dir: PathBuf,
    current_dir: PathBuf,
    activity_dir: PathBuf,
    offline_network: String,
    index_file: String,
    name_file: String,
    hostlists: Vec<String>,
    retention_secs: i64,
    idle_secs: i64,
}

fn days_from_civil(year: i64, month: u32, day: u32) -> Option<i64> {
    if !(1..=12).contains(&month) || !(1..=31).contains(&day) {
        return None;
    }
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let yoe = y.rem_euclid(400);
    let m = i64::from(month);
    let d = i64::from(day);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some(era * 146_097 + doe - 719_468)
}

fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = if m <= 2 { y + 1 } else { y };
    (year, m as u32, d as u32)
}

fn parse_log_timestamp(line: &str) -> Option<i64> {
    let b = line.as_bytes();
    if b.len() < 19 {
        return None;
    }
    if b[2] != b'.' || b[5] != b'.' || b[10] != b' ' || b[13] != b':' || b[16] != b':' {
        return None;
    }
    let day: u32 = line.get(0..2)?.parse().ok()?;
    let month: u32 = line.get(3..5)?.parse().ok()?;
    let year: i64 = line.get(6..10)?.parse().ok()?;
    let hour: i64 = line.get(11..13)?.parse().ok()?;
    let minute: i64 = line.get(14..16)?.parse().ok()?;
    let second: i64 = line.get(17..19)?.parse().ok()?;
    if !(0..=23).contains(&hour) || !(0..=59).contains(&minute) || !(0..=60).contains(&second) {
        return None;
    }
    let days = days_from_civil(year, month, day)?;
    Some(days * 86_400 + hour * 3600 + minute * 60 + second)
}

fn format_stamp(epoch: i64) -> String {
    let days = epoch.div_euclid(86_400);
    let secs = epoch.rem_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    let hour = secs / 3600;
    let minute = (secs % 3600) / 60;
    format!("{year:04}{month:02}{day:02}-{hour:02}{minute:02}")
}

fn parse_adding_line(line: &str) -> Option<(i64, &str, &str)> {
    let stamp = parse_log_timestamp(line)?;
    let rest = line.get(19..)?.strip_prefix(" : ")?;
    let (domain, tail) = rest.split_once(" : ")?;
    if domain.is_empty() || domain.contains(' ') {
        return None;
    }
    let target_path = tail.rsplit_once(" : adding to ")?.1.trim();
    let target = target_path.rsplit('/').next().unwrap_or(target_path);
    if target.is_empty() {
        return None;
    }
    Some((stamp, domain, target))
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

fn write_private_atomic(path: &Path, content: &str) -> std::io::Result<()> {
    let staged = PathBuf::from(format!("{}.staged", path.display()));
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

fn ensure_private_file(path: &Path) {
    let _ = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path);
}

fn chmod_private_files(folder: &Path) {
    if let Ok(entries) = fs::read_dir(folder) {
        for entry in entries.flatten() {
            if let Ok(ft) = entry.file_type()
                && ft.is_file()
            {
                let _ = fs::set_permissions(entry.path(), fs::Permissions::from_mode(0o600));
            }
        }
    }
}

fn run_cleanup(cfg: &Config, now: i64) -> std::io::Result<()> {
    let domain_cutoff = now.saturating_sub(cfg.retention_secs);
    let folder_cutoff = now.saturating_sub(cfg.idle_secs);

    if !fs::symlink_metadata(&cfg.networks_dir).is_ok_and(|m| m.is_dir()) {
        return Ok(());
    }

    fs::create_dir_all(&cfg.activity_dir)?;
    let live = fs::canonicalize(&cfg.current_dir).ok();

    if let Ok(entries) = fs::read_dir(&cfg.activity_dir) {
        for entry in entries.flatten() {
            if let Ok(ft) = entry.file_type()
                && ft.is_symlink()
            {
                let _ = fs::remove_file(entry.path());
            }
        }
    }

    let mut folders: Vec<PathBuf> = fs::read_dir(&cfg.networks_dir)?
        .flatten()
        .filter(|entry| entry.file_type().is_ok_and(|ft| ft.is_dir()))
        .map(|entry| entry.path())
        .collect();
    folders.sort();

    for folder in folders {
        let netid = match folder.file_name().and_then(|n| n.to_str()) {
            Some(name) => name.to_owned(),
            None => continue,
        };

        let folder_mtime = fs::metadata(&folder)
            .and_then(|m| m.modified())
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_secs() as i64)
            .unwrap_or(0);

        let activity_path = folder.join("activity");
        let recorded = fs::read_to_string(&activity_path)
            .ok()
            .and_then(|s| s.trim().parse::<i64>().ok())
            .filter(|&v| v > 0)
            .unwrap_or(0);

        let index_path = folder.join(&cfg.index_file);
        let debug_path = folder.join("debug.log");
        ensure_private_file(&index_path);
        ensure_private_file(&debug_path);

        let mut first_seen: HashMap<String, HashMap<String, i64>> = HashMap::new();
        let mut previous: i64 = 0;
        if let Ok(index_text) = fs::read_to_string(&index_path) {
            for row in index_text.lines() {
                let mut cols = row.split('\t');
                let (Some(ts_raw), Some(list), Some(domain)) =
                    (cols.next(), cols.next(), cols.next())
                else {
                    continue;
                };
                if let Ok(ts) = ts_raw.parse::<i64>() {
                    if ts > previous {
                        previous = ts;
                    }
                    first_seen
                        .entry(list.to_owned())
                        .or_default()
                        .insert(domain.to_owned(), ts);
                }
            }
        }

        let debug_text = fs::read_to_string(&debug_path).unwrap_or_default();
        let mut logged: HashMap<String, HashMap<String, i64>> = HashMap::new();
        for line in debug_text.lines() {
            if let Some((stamp, domain, target)) = parse_adding_line(line) {
                logged
                    .entry(target.to_owned())
                    .or_default()
                    .entry(domain.to_owned())
                    .and_modify(|cur| {
                        if stamp > *cur {
                            *cur = stamp;
                        }
                    })
                    .or_insert(stamp);
            }
        }

        let mut staged_index = String::new();
        let mut latest_kept: i64 = 0;

        for list in &cfg.hostlists {
            let list_path = folder.join(list);
            if !fs::symlink_metadata(&list_path).is_ok_and(|m| m.is_file()) {
                continue;
            }
            let content = fs::read_to_string(&list_path).unwrap_or_default();
            let mut written: HashSet<&str> = HashSet::new();
            let mut kept_list = String::new();
            let list_first_seen = first_seen.get(list);
            let list_logged = logged.get(list);

            for line in content.lines() {
                let domain = line.trim();
                if domain.is_empty() || !written.insert(domain) {
                    continue;
                }
                let stamp = list_first_seen
                    .and_then(|map| map.get(domain).copied())
                    .or_else(|| list_logged.and_then(|map| map.get(domain).copied()))
                    .unwrap_or(now);
                if stamp < domain_cutoff {
                    continue;
                }
                if stamp > latest_kept {
                    latest_kept = stamp;
                }
                let _ = writeln!(kept_list, "{domain}");
                let _ = writeln!(staged_index, "{stamp}\t{list}\t{domain}");
            }
            write_private_atomic(&list_path, &kept_list)?;
        }

        write_private_atomic(&index_path, &staged_index)?;

        let mut kept_debug = String::new();
        let mut drop_block = false;
        for line in debug_text.lines() {
            if let Some(stamp) = parse_log_timestamp(line) {
                if stamp >= 0 && stamp < domain_cutoff {
                    drop_block = true;
                    continue;
                }
                drop_block = false;
                let _ = writeln!(kept_debug, "{line}");
            } else if !drop_block {
                let _ = writeln!(kept_debug, "{line}");
            }
        }
        write_private_atomic(&debug_path, &kept_debug)?;

        let mut activity = recorded.max(previous).max(latest_kept);
        if activity <= 0 {
            activity = folder_mtime;
        }
        write_private_atomic(&activity_path, &format!("{activity}\n"))?;
        chmod_private_files(&folder);

        let is_live = live
            .as_ref()
            .zip(fs::canonicalize(&folder).ok().as_ref())
            .is_some_and(|(a, b)| a == b);

        if netid != cfg.offline_network && activity < folder_cutoff && !is_live {
            let _ = fs::remove_dir_all(&folder);
            continue;
        }

        let name_path = folder.join(&cfg.name_file);
        let raw_label = fs::read_to_string(&name_path)
            .ok()
            .and_then(|s| s.lines().next().map(str::to_owned))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| netid.clone());
        let label = sanitize_label(&raw_label);
        let stamp = format_stamp(activity);
        let short_id = netid.split('-').next().unwrap_or(&netid);
        let link_path = cfg
            .activity_dir
            .join(format!("{stamp}--{label}--{short_id}"));
        let _ = fs::remove_file(&link_path);
        let _ = symlink(format!("../networks/{netid}"), &link_path);
    }

    Ok(())
}

fn main() {
    let state_dir = PathBuf::from(STATE_DIR);
    if let (Ok(self_meta), Ok(dir_meta)) = (fs::metadata("/proc/self"), fs::metadata(&state_dir))
        && self_meta.uid() != dir_meta.uid()
    {
        eprintln!(
            "zapret state belongs to uid {}, start this through its systemd unit",
            dir_meta.uid()
        );
        process::exit(1);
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

    let retention_days: i64 = RETENTION_DAYS_RAW.parse().unwrap_or(30);
    let idle_days: i64 = IDLE_DAYS_RAW.parse().unwrap_or(90);

    let cfg = Config {
        networks_dir: PathBuf::from(NETWORKS_DIR),
        current_dir: PathBuf::from(CURRENT_DIR),
        activity_dir: PathBuf::from(ACTIVITY_DIR),
        offline_network: OFFLINE_NETWORK.to_owned(),
        index_file: INDEX_FILE.to_owned(),
        name_file: NAME_FILE.to_owned(),
        hostlists: HOSTLISTS_RAW
            .lines()
            .filter(|line| !line.is_empty())
            .map(str::to_owned)
            .collect(),
        retention_secs: retention_days.saturating_mul(86_400),
        idle_secs: idle_days.saturating_mul(86_400),
    };

    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);

    if let Err(err) = run_cleanup(&cfg, now) {
        eprintln!("zapret cleanup failed: {err}");
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_root(label: &str) -> PathBuf {
        let dir =
            std::env::temp_dir().join(format!("zapret-cleanup-test-{}-{label}", process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn civil_date_roundtrip_and_log_parser() {
        let ts = parse_log_timestamp("19.12.2026 23:45:00 : example.com : adding").unwrap();
        assert_eq!(format_stamp(ts), "20261219-2345");

        let parsed = parse_adding_line(
            "19.12.2026 23:45:00 : blocked.example : reason : adding to /var/lib/zapret/current/https-ipv4.txt",
        )
        .unwrap();
        assert_eq!(parsed.0, ts);
        assert_eq!(parsed.1, "blocked.example");
        assert_eq!(parsed.2, "https-ipv4.txt");
    }

    #[test]
    fn cleanup_prunes_aged_domains_deletes_idle_and_protects_live_and_offline() {
        let root = temp_root("lifecycle");
        let networks = root.join("networks");
        let activity = root.join("by-activity");
        let current = root.join("current");
        fs::create_dir_all(&networks).unwrap();
        fs::create_dir_all(&activity).unwrap();

        let now = parse_log_timestamp("20.12.2026 12:00:00").unwrap();
        let recent = now - 5 * 86_400;
        let old_domain = now - 40 * 86_400;
        let ancient_net = now - 100 * 86_400;

        let live_net = networks.join("1111-live");
        fs::create_dir_all(&live_net).unwrap();
        fs::write(live_net.join("name"), "Home WiFi!\n").unwrap();
        fs::write(
            live_net.join("https-ipv4.txt"),
            "keep.test\nkeep.test\nexpired.test\nfresh.test\n",
        )
        .unwrap();
        fs::write(
            live_net.join("added.tsv"),
            format!(
                "{recent}\thttps-ipv4.txt\tkeep.test\n{old_domain}\thttps-ipv4.txt\texpired.test\n"
            ),
        )
        .unwrap();
        fs::write(
            live_net.join("debug.log"),
            "01.01.2020 00:00:00 : old.test : x\ncontinuation\n19.12.2026 10:00:00 : keep.test : y\n",
        )
        .unwrap();
        symlink("networks/1111-live", &current).unwrap();

        let stale_net = networks.join("2222-stale");
        fs::create_dir_all(&stale_net).unwrap();
        fs::write(stale_net.join("activity"), format!("{ancient_net}\n")).unwrap();

        let offline_net = networks.join("_offline");
        fs::create_dir_all(&offline_net).unwrap();
        fs::write(offline_net.join("activity"), format!("{ancient_net}\n")).unwrap();

        let outside = root.join("outside");
        fs::create_dir_all(&outside).unwrap();
        fs::write(outside.join("sentinel"), "keep").unwrap();
        symlink(&outside, networks.join("9999-link")).unwrap();

        let cfg = Config {
            networks_dir: networks.clone(),
            current_dir: current,
            activity_dir: activity.clone(),
            offline_network: "_offline".to_owned(),
            index_file: "added.tsv".to_owned(),
            name_file: "name".to_owned(),
            hostlists: vec!["https-ipv4.txt".to_owned()],
            retention_secs: 30 * 86_400,
            idle_secs: 90 * 86_400,
        };

        run_cleanup(&cfg, now).unwrap();

        assert_eq!(
            fs::read_to_string(live_net.join("https-ipv4.txt")).unwrap(),
            "keep.test\nfresh.test\n"
        );
        assert_eq!(
            fs::read_to_string(live_net.join("debug.log")).unwrap(),
            "19.12.2026 10:00:00 : keep.test : y\n"
        );
        assert!(!stale_net.exists());
        assert!(offline_net.exists());
        assert_eq!(
            fs::read_to_string(outside.join("sentinel")).unwrap(),
            "keep"
        );

        let links: Vec<String> = fs::read_dir(&activity)
            .unwrap()
            .flatten()
            .filter_map(|e| e.file_name().into_string().ok())
            .collect();
        assert!(links.iter().any(|name| name.contains("Home_WiFi_--1111")));
        assert!(links.iter().any(|name| name.contains("_offline--_offline")));

        let _ = fs::remove_dir_all(&root);
    }
}
