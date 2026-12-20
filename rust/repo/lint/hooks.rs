use super::git::git_output;
use std::fs;
use std::os::unix::fs::symlink;
use std::path::Path;
use std::process::ExitCode;

fn install_hooks_in_dir(hooks_dir: &Path, pairs: &[(&str, &str)]) -> Result<(), String> {
    fs::create_dir_all(hooks_dir)
        .map_err(|err| format!("failed to create {}: {err}", hooks_dir.display()))?;
    for &(name, target) in pairs {
        let link_path = hooks_dir.join(name);
        if fs::read_link(&link_path).ok().as_deref() == Some(Path::new(target)) {
            continue;
        }
        if fs::symlink_metadata(&link_path).is_ok() {
            fs::remove_file(&link_path)
                .map_err(|err| format!("failed to replace {}: {err}", link_path.display()))?;
        }
        symlink(target, &link_path)
            .map_err(|err| format!("failed to link {}: {err}", link_path.display()))?;
        println!("installed {name} hook -> {target}");
    }
    Ok(())
}

pub(super) fn run_install_hooks(specs: &[String]) -> ExitCode {
    let Ok(git_dir_raw) = git_output(&["rev-parse", "--git-dir"]) else {
        return ExitCode::SUCCESS;
    };
    let git_dir = git_dir_raw.trim();
    if git_dir.is_empty() {
        return ExitCode::SUCCESS;
    }

    let mut pairs = Vec::with_capacity(specs.len());
    for spec in specs {
        let Some((name, target)) = spec.split_once('=') else {
            eprintln!("nixos-lint: expected <name>=<target>, found '{spec}'");
            return ExitCode::from(2);
        };
        if name.is_empty() || target.is_empty() {
            eprintln!("nixos-lint: expected non-empty <name>=<target>, found '{spec}'");
            return ExitCode::from(2);
        }
        pairs.push((name, target));
    }

    let hooks_dir = Path::new(git_dir).join("hooks");
    match install_hooks_in_dir(&hooks_dir, &pairs) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("nixos-lint: {err}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::env;
    use std::time::{SystemTime, UNIX_EPOCH};
    #[test]
    fn installs_and_updates_git_hook_symlinks() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = env::temp_dir().join(format!("nixos-lint-hooks-{}-{nanos}", std::process::id()));
        let hooks = dir.join("hooks");

        install_hooks_in_dir(&hooks, &[("pre-commit", "/bin/a"), ("pre-push", "/bin/b")]).unwrap();
        assert_eq!(
            fs::read_link(hooks.join("pre-commit")).unwrap(),
            Path::new("/bin/a")
        );
        assert_eq!(
            fs::read_link(hooks.join("pre-push")).unwrap(),
            Path::new("/bin/b")
        );

        install_hooks_in_dir(&hooks, &[("pre-commit", "/bin/c")]).unwrap();
        assert_eq!(
            fs::read_link(hooks.join("pre-commit")).unwrap(),
            Path::new("/bin/c")
        );

        let _ = fs::remove_dir_all(dir);
    }
}
