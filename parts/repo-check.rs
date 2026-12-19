#![forbid(unsafe_code)]

use std::env;
use std::fs;
use std::path::Path;
use std::process;

fn is_forbidden_ext(ext: &str) -> bool {
    matches!(ext, "sh" | "c" | "awk" | "jq")
}

fn check_line(ext: &str, line: &str) -> bool {
    let trimmed = line.trim_start();
    match ext {
        "nix" => trimmed.starts_with('#'),
        "lua" => trimmed.starts_with("--"),
        "kdl" | "rs" | "mjs" => trimmed.starts_with("//") || trimmed.starts_with("/*"),
        "css" => line.contains("/*"),
        _ => false,
    }
}

fn check_content(ext: &str, content: &str) -> Vec<(usize, String)> {
    let mut hits = Vec::new();
    for (idx, line) in content.lines().enumerate() {
        if check_line(ext, line) {
            hits.push((idx + 1, line.to_owned()));
        }
    }
    hits
}

fn walk(dir: &Path, violations: &mut Vec<String>) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let mut paths: Vec<_> = entries.filter_map(|e| e.ok().map(|x| x.path())).collect();
    paths.sort();

    for path in paths {
        let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
            continue;
        };
        if matches!(name, ".git" | "result" | "target") {
            continue;
        }
        let Ok(meta) = fs::symlink_metadata(&path) else {
            continue;
        };
        if meta.file_type().is_symlink() {
            continue;
        }
        if meta.is_dir() {
            walk(&path, violations);
            continue;
        }
        let Some(ext) = path.extension().and_then(|s| s.to_str()) else {
            continue;
        };
        if is_forbidden_ext(ext) {
            violations.push(format!("{}: disallowed legacy .{ext} file", path.display()));
            continue;
        }
        if !matches!(ext, "nix" | "lua" | "kdl" | "rs" | "mjs" | "css") {
            continue;
        }
        let Ok(content) = fs::read_to_string(&path) else {
            continue;
        };
        for (line_no, line) in check_content(ext, &content) {
            violations.push(format!("{}:{}: {}", path.display(), line_no, line));
        }
    }
}

fn main() {
    let root = env::args().nth(1).unwrap_or_else(|| ".".to_owned());
    let mut violations = Vec::new();
    walk(Path::new(&root), &mut violations);
    if !violations.is_empty() {
        for v in &violations {
            eprintln!("{v}");
        }
        process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flags_comments_across_supported_languages() {
        assert_eq!(check_content("nix", "  # nope\n{ a = 1; }\n").len(), 1);
        assert_eq!(check_content("lua", "-- nope\nlocal x = 1\n").len(), 1);
        assert_eq!(
            check_content(
                "rs",
                "#![forbid(unsafe_code)]\n  // bad\n/* block */\nlet u = \"https://a\";\n"
            )
            .len(),
            2
        );
        assert_eq!(check_content("kdl", "  // bad\nwindow-rule {}\n").len(), 1);
        assert_eq!(
            check_content("mjs", "/* bad */\nconst u = 'https://a';\n").len(),
            1
        );
        assert_eq!(
            check_content("css", "body { /* bad */ color: red; }\n").len(),
            1
        );
    }

    #[test]
    fn flags_forbidden_legacy_extensions() {
        assert!(is_forbidden_ext("sh"));
        assert!(is_forbidden_ext("c"));
        assert!(is_forbidden_ext("awk"));
        assert!(is_forbidden_ext("jq"));
        assert!(!is_forbidden_ext("rs"));
        assert!(!is_forbidden_ext("nix"));
    }
}
