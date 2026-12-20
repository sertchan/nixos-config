#![forbid(unsafe_code)]

use std::env;
use std::os::unix::process::CommandExt;
use std::path::Path;
use std::process::{self, Command};

const GIT_BIN: &str = match option_env!("GIT_BIN") {
    Some(v) => v,
    None => "git",
};

const LINT_BIN: &str = match option_env!("LINT_BIN") {
    Some(v) => v,
    None => "nixos-lint",
};

const NH_BIN: &str = match option_env!("NH_BIN") {
    Some(v) => v,
    None => "nh",
};

const NIX_BIN: &str = match option_env!("NIX_BIN") {
    Some(v) => v,
    None => "nix",
};

const SYSTEMCTL_BIN: &str = match option_env!("SYSTEMCTL_BIN") {
    Some(v) => v,
    None => "systemctl",
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Action {
    Build,
    Check,
    History,
    Outdated,
    Repl,
    Upgrade,
}

#[derive(Debug, PartialEq, Eq)]
struct Spec {
    program: String,
    args: Vec<String>,
    cwd: Option<String>,
}

fn parse_action(name: &str) -> Option<Action> {
    match name {
        "build" => Some(Action::Build),
        "check" => Some(Action::Check),
        "history" => Some(Action::History),
        "outdated" => Some(Action::Outdated),
        "repl" => Some(Action::Repl),
        "upgrade" => Some(Action::Upgrade),
        _ => None,
    }
}

fn resolve_invocation(args: &[String]) -> Result<(Action, Vec<String>), Option<String>> {
    let argv0 = args.first().map(String::as_str).unwrap_or("");
    let basename = Path::new(argv0)
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("");

    if let Some(action) = parse_action(basename) {
        return Ok((action, args[1..].to_vec()));
    }

    let Some(sub) = args.get(1).map(String::as_str) else {
        return Err(None);
    };
    if matches!(sub, "-h" | "--help" | "help") {
        return Err(None);
    }

    match parse_action(sub) {
        Some(action) => Ok((action, args[2..].to_vec())),
        None => Err(Some(sub.to_owned())),
    }
}

fn build_spec(action: Action, root: &str, extra: &[String]) -> Spec {
    let mut args = Vec::new();
    let (program, cwd) = match action {
        Action::Build => {
            args.extend(["os".to_owned(), "build".to_owned(), root.to_owned()]);
            (NH_BIN, None)
        }
        Action::Check => {
            args.extend(["flake".to_owned(), "check".to_owned()]);
            (NIX_BIN, Some(root.to_owned()))
        }
        Action::History => {
            args.extend([
                "profile".to_owned(),
                "history".to_owned(),
                "--profile".to_owned(),
                "/nix/var/nix/profiles/system".to_owned(),
            ]);
            (NIX_BIN, None)
        }
        Action::Outdated => {
            args.extend(["outdated".to_owned(), root.to_owned()]);
            (LINT_BIN, None)
        }
        Action::Repl => {
            args.extend(["repl".to_owned(), root.to_owned()]);
            (NIX_BIN, None)
        }
        Action::Upgrade => {
            args.extend(["start".to_owned(), "signed-upgrade.service".to_owned()]);
            (SYSTEMCTL_BIN, None)
        }
    };
    args.extend(extra.iter().cloned());
    Spec {
        program: program.to_owned(),
        args,
        cwd,
    }
}

fn repo_root() -> String {
    Command::new(GIT_BIN)
        .args(["rev-parse", "--show-toplevel"])
        .output()
        .ok()
        .filter(|out| out.status.success())
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .or_else(|| env::var("NH_FLAKE").ok().filter(|s| !s.trim().is_empty()))
        .unwrap_or_else(|| {
            env::current_dir()
                .map(|p| p.to_string_lossy().into_owned())
                .unwrap_or_else(|_| ".".to_owned())
        })
}

fn print_usage() {
    eprintln!("usage: nixos-task <build|check|history|outdated|repl|upgrade> [args...]");
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let (action, extra) = match resolve_invocation(&args) {
        Ok(pair) => pair,
        Err(None) => {
            print_usage();
            process::exit(0);
        }
        Err(Some(unknown)) => {
            eprintln!("nixos-task: unknown command '{unknown}'");
            print_usage();
            process::exit(2);
        }
    };

    let root = repo_root();
    let spec = build_spec(action, &root, &extra);
    let mut cmd = Command::new(&spec.program);
    if let Some(dir) = &spec.cwd {
        cmd.current_dir(dir);
    }
    let err = cmd.args(&spec.args).exec();
    eprintln!("nixos-task: failed to exec {}: {err}", spec.program);
    process::exit(1);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vec_s(items: &[&str]) -> Vec<String> {
        items.iter().map(|s| (*s).to_owned()).collect()
    }

    #[test]
    fn resolves_action_from_symlink_argv0() {
        let args = vec_s(&["/nix/store/abc-nixos-task-build/bin/build", "--dry"]);
        let (action, extra) = resolve_invocation(&args).expect("symlink action");
        assert_eq!(action, Action::Build);
        assert_eq!(extra, vec_s(&["--dry"]));
    }

    #[test]
    fn resolves_action_from_subcommand() {
        let args = vec_s(&["nixos-task", "check", "--no-build"]);
        let (action, extra) = resolve_invocation(&args).expect("subcommand action");
        assert_eq!(action, Action::Check);
        assert_eq!(extra, vec_s(&["--no-build"]));
    }

    #[test]
    fn rejects_unknown_subcommand_and_accepts_help() {
        assert_eq!(
            resolve_invocation(&vec_s(&["nixos-task", "bogus"])),
            Err(Some("bogus".to_owned()))
        );
        assert_eq!(resolve_invocation(&vec_s(&["nixos-task"])), Err(None));
        assert_eq!(
            resolve_invocation(&vec_s(&["nixos-task", "--help"])),
            Err(None)
        );
    }

    #[test]
    fn builds_expected_command_specs() {
        let root = "/repo";
        assert_eq!(
            build_spec(Action::Build, root, &vec_s(&["--ask"])),
            Spec {
                program: NH_BIN.to_owned(),
                args: vec_s(&["os", "build", "/repo", "--ask"]),
                cwd: None,
            }
        );
        assert_eq!(
            build_spec(Action::Check, root, &vec_s(&["--show-trace"])),
            Spec {
                program: NIX_BIN.to_owned(),
                args: vec_s(&["flake", "check", "--show-trace"]),
                cwd: Some("/repo".to_owned()),
            }
        );
        assert_eq!(
            build_spec(Action::History, root, &[]),
            Spec {
                program: NIX_BIN.to_owned(),
                args: vec_s(&[
                    "profile",
                    "history",
                    "--profile",
                    "/nix/var/nix/profiles/system",
                ]),
                cwd: None,
            }
        );
        assert_eq!(
            build_spec(Action::Outdated, root, &[]),
            Spec {
                program: LINT_BIN.to_owned(),
                args: vec_s(&["outdated", "/repo"]),
                cwd: None,
            }
        );
        assert_eq!(
            build_spec(Action::Repl, root, &[]),
            Spec {
                program: NIX_BIN.to_owned(),
                args: vec_s(&["repl", "/repo"]),
                cwd: None,
            }
        );
        assert_eq!(
            build_spec(Action::Upgrade, root, &[]),
            Spec {
                program: SYSTEMCTL_BIN.to_owned(),
                args: vec_s(&["start", "signed-upgrade.service"]),
                cwd: None,
            }
        );
    }
}
