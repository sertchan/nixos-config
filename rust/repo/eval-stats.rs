#![forbid(unsafe_code)]

use nixos_json::{Json, parse as parse_json};
use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

const NIX_BIN: &str = match option_env!("NIX_BIN") {
    Some(v) => v,
    None => "nix",
};

const DEFAULT_ATTR: &str =
    ".#nixosConfigurations.arda-nirvana.config.system.build.toplevel.drvPath";
const MIB: f64 = 1_048_576.0;

fn flatten_metrics(prefix: &str, value: &Json, out: &mut BTreeMap<String, f64>) {
    match value {
        Json::Number(raw) => {
            if let Ok(parsed) = raw.parse::<f64>()
                && !prefix.is_empty()
            {
                out.insert(prefix.to_owned(), parsed);
            }
        }
        Json::Object(entries) => {
            for (key, child) in entries {
                let next = if prefix.is_empty() {
                    key.clone()
                } else {
                    format!("{prefix}.{key}")
                };
                flatten_metrics(&next, child, out);
            }
        }
        _ => {}
    }
}

fn parse_stats(raw: &[u8]) -> Result<BTreeMap<String, f64>, String> {
    let Some(doc) = parse_json(raw) else {
        return Err("invalid json in nix eval stats".to_owned());
    };
    let mut metrics = BTreeMap::new();
    flatten_metrics("", &doc, &mut metrics);
    if metrics.is_empty() {
        return Err("no numeric metrics found in stats json".to_owned());
    }
    Ok(metrics)
}

fn metric_rank(name: &str) -> (u8, &str) {
    if name.starts_with("time.") || name == "cpuTime" {
        (0, name)
    } else if name.starts_with("gc.") {
        (1, name)
    } else if name.ends_with(".bytes") {
        (2, name)
    } else {
        (3, name)
    }
}

fn format_value(name: &str, value: f64) -> String {
    if name == "time.gcFraction" {
        format!("{:.2}%", value * 100.0)
    } else if name.starts_with("time.") || name == "cpuTime" {
        format!("{value:.2} s")
    } else if name.ends_with(".bytes") || name == "gc.heapSize" || name == "gc.totalBytes" {
        format!("{:.2} MiB", value / MIB)
    } else {
        format!("{value:.0}")
    }
}

fn format_delta(before: f64, after: f64) -> String {
    let diff = after - before;
    if before.abs() < f64::EPSILON {
        if diff.abs() < f64::EPSILON {
            "0.00%".to_owned()
        } else {
            "n/a".to_owned()
        }
    } else {
        let pct = (diff / before) * 100.0;
        format!("{pct:+.2}%")
    }
}

fn render_summary(attr: &str, wall_secs: f64, metrics: &BTreeMap<String, f64>) -> String {
    let mut out = format!("eval-stats: {attr} (wall {wall_secs:.2} s)\n");
    let keys = [
        "time.cpu",
        "time.gc",
        "time.gcFraction",
        "gc.cycles",
        "gc.heapSize",
        "gc.totalBytes",
        "nrThunks",
        "nrFunctionCalls",
        "values.number",
        "values.bytes",
        "sets.number",
        "sets.bytes",
        "envs.number",
        "envs.bytes",
    ];
    for key in keys {
        if let Some(val) = metrics.get(key) {
            let formatted = format_value(key, *val);
            out.push_str(&format!("  {key:<24} {formatted:>14}\n"));
        }
    }
    out
}

fn render_comparison(before: &BTreeMap<String, f64>, after: &BTreeMap<String, f64>) -> String {
    let mut keys: Vec<&str> = before
        .keys()
        .filter(|k| after.contains_key(*k))
        .map(String::as_str)
        .collect();
    keys.sort_by_key(|k| metric_rank(k));

    let mut out = format!(
        "{:<28} {:>14} {:>14} {:>10}\n",
        "metric", "before", "after", "delta"
    );
    for key in keys {
        let Some(b) = before.get(key) else {
            continue;
        };
        let Some(a) = after.get(key) else {
            continue;
        };
        let bf = format_value(key, *b);
        let af = format_value(key, *a);
        let df = format_delta(*b, *a);
        out.push_str(&format!("{key:<28} {bf:>14} {af:>14} {df:>10}\n"));
    }
    out
}

fn temp_stats_path() -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    env::temp_dir().join(format!(
        "nixos-eval-stats-{}-{nanos}.json",
        std::process::id()
    ))
}

type Metrics = BTreeMap<String, f64>;

fn measure(attr: &str, save_to: Option<&Path>) -> Result<(Metrics, f64), String> {
    let stats_path = match save_to {
        Some(path) => path.to_path_buf(),
        None => temp_stats_path(),
    };
    let started = Instant::now();
    let status = Command::new(NIX_BIN)
        .env("NIX_SHOW_STATS", "1")
        .env("NIX_SHOW_STATS_PATH", &stats_path)
        .args(["eval", "--no-eval-cache", "--raw", attr])
        .stdout(std::process::Stdio::null())
        .status()
        .map_err(|err| format!("failed to run nix eval: {err}"))?;
    let wall = started.elapsed().as_secs_f64();

    if !status.success() {
        if save_to.is_none() {
            let _ = fs::remove_file(&stats_path);
        }
        return Err(format!("nix eval {attr} exited with {status}"));
    }

    let raw = fs::read(&stats_path)
        .map_err(|err| format!("failed to read {}: {err}", stats_path.display()))?;
    if save_to.is_none() {
        let _ = fs::remove_file(&stats_path);
    }

    Ok((parse_stats(&raw)?, wall))
}

fn run_measure(attr: &str, save_to: Option<&Path>) -> Result<(), String> {
    let (metrics, wall) = measure(attr, save_to)?;
    print!("{}", render_summary(attr, wall, &metrics));
    Ok(())
}

const BUDGETS: [(&str, f64); 3] = [
    ("cpuTime", 20.0),
    ("gc.totalBytes", 10.0),
    ("nrThunks", 10.0),
];

fn median(samples: &[Metrics; 3], key: &str) -> Result<f64, String> {
    let mut values = [0.0; 3];
    for (value, sample) in values.iter_mut().zip(samples) {
        *value = sample
            .get(key)
            .copied()
            .filter(|v| v.is_finite() && *v > 0.0)
            .ok_or_else(|| format!("missing or invalid metric {key}"))?;
    }
    values.sort_by(f64::total_cmp);
    Ok(values[1])
}

fn check_samples(before: &[Metrics; 3], after: &[Metrics; 3]) -> Result<(), String> {
    let mut exceeded = Vec::new();
    for (key, limit) in BUDGETS {
        let base = median(before, key)?;
        let current = median(after, key)?;
        println!(
            "{key}: {} -> {} ({}, limit +{limit:.2}%)",
            format_value(key, base),
            format_value(key, current),
            format_delta(base, current)
        );
        if (current - base) * 100.0 > base * limit {
            exceeded.push(key);
        }
    }
    if exceeded.is_empty() {
        Ok(())
    } else {
        Err(format!("regression in {}", exceeded.join(", ")))
    }
}

fn run_check(baseline: &str, candidate: &str) -> Result<(), String> {
    let mut before = [Metrics::new(), Metrics::new(), Metrics::new()];
    let mut after = before.clone();
    for (base, current) in before.iter_mut().zip(&mut after) {
        *base = measure(baseline, None)?.0;
        *current = measure(candidate, None)?.0;
    }
    check_samples(&before, &after)
}

fn run_compare(before_path: &Path, after_path: &Path) -> Result<(), String> {
    let before_raw = fs::read(before_path)
        .map_err(|err| format!("failed to read {}: {err}", before_path.display()))?;
    let after_raw = fs::read(after_path)
        .map_err(|err| format!("failed to read {}: {err}", after_path.display()))?;
    let before = parse_stats(&before_raw)?;
    let after = parse_stats(&after_raw)?;
    print!("{}", render_comparison(&before, &after));
    Ok(())
}

fn revision_attr(rev: &str) -> Result<String, String> {
    if !matches!(rev.len(), 40 | 64) || !rev.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err("expected a full Git commit ID".to_owned());
    }
    Ok(DEFAULT_ATTR.replacen(".#", &format!("git+file:.?rev={rev}#"), 1))
}

fn usage() -> &'static str {
    "usage:\n  nixos-eval-stats [--out <file>] [flake-attr]\n  nixos-eval-stats compare <before.json> <after.json>\n  nixos-eval-stats check [baseline-attr candidate-attr]\n  nixos-eval-stats check-revisions <base> <head>\n"
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        Some("-h" | "--help") => {
            print!("{}", usage());
            Ok(())
        }
        Some("check-revisions") => match &args[1..] {
            [base, head] => {
                revision_attr(base).and_then(|before| run_check(&before, &revision_attr(head)?))
            }
            _ => Err(usage().to_owned()),
        },
        Some("check") => match &args[1..] {
            [] => run_check(
                &DEFAULT_ATTR.replacen(".#", "git+file:.?ref=HEAD#", 1),
                DEFAULT_ATTR,
            ),
            [baseline, candidate] => run_check(baseline, candidate),
            _ => Err(usage().to_owned()),
        },
        Some("compare") => {
            if args.len() == 3 {
                run_compare(Path::new(&args[1]), Path::new(&args[2]))
            } else {
                Err(usage().to_owned())
            }
        }
        Some("--out") => match args.get(1) {
            Some(path) => {
                let attr = args.get(2).map_or(DEFAULT_ATTR, String::as_str);
                run_measure(attr, Some(Path::new(path)))
            }
            None => Err(usage().to_owned()),
        },
        Some(attr) if args.len() == 1 => run_measure(attr, None),
        None => run_measure(DEFAULT_ATTR, None),
        _ => Err(usage().to_owned()),
    };

    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("eval-stats: {err}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_nested_stats_and_computes_deltas() {
        let before = br#"{"time":{"cpu":1.0,"gc":0.1,"gcFraction":0.1},"gc":{"heapSize":104857600},"nrThunks":1000}"#;
        let after = br#"{"time":{"cpu":0.8,"gc":0.05,"gcFraction":0.0625},"gc":{"heapSize":83886080},"nrThunks":800}"#;

        let b = parse_stats(before).expect("before stats");
        let a = parse_stats(after).expect("after stats");

        assert_eq!(format_value("time.cpu", b["time.cpu"]), "1.00 s");
        assert_eq!(
            format_value("time.gcFraction", b["time.gcFraction"]),
            "10.00%"
        );
        assert_eq!(format_value("gc.heapSize", b["gc.heapSize"]), "100.00 MiB");
        assert_eq!(format_delta(b["time.cpu"], a["time.cpu"]), "-20.00%");

        let table = render_comparison(&b, &a);
        assert!(table.contains("time.cpu"));
        assert!(table.contains("-20.00%"));
        assert!(table.contains("80.00 MiB"));
    }

    #[test]
    fn revision_comparisons_require_exact_commits() {
        let rev = "a".repeat(40);
        let attr = revision_attr(&rev).expect("full id");
        assert!(attr.starts_with(&format!("git+file:.?rev={rev}#")));
        assert!(attr.ends_with(".drvPath"));
        assert!(revision_attr("HEAD").is_err());
        assert!(revision_attr(&"z".repeat(40)).is_err());
    }

    #[test]
    fn regression_check_uses_medians_and_requires_complete_samples() {
        let before = std::array::from_fn(|_| {
            Metrics::from_iter(BUDGETS.map(|(k, _)| (k.to_owned(), 100.0)))
        });
        for (key, limit) in BUDGETS {
            let mut after = before.clone();
            after[0].insert(key.to_owned(), 1000.0);
            after[1].insert(key.to_owned(), 100.0 + limit);
            assert!(check_samples(&before, &after).is_ok());
            after[1].insert(key.to_owned(), 101.0 + limit);
            assert!(check_samples(&before, &after).is_err());
            after[1].remove(key);
            assert!(check_samples(&before, &after).is_err());
        }
    }

    #[test]
    fn rejects_invalid_or_empty_stats() {
        assert!(parse_stats(b"not-json").is_err());
        assert!(parse_stats(b"{}").is_err());
    }
}
