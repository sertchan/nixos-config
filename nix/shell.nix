{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;

  lint = import ./lint.nix {inherit pkgs rust;};
  preCommit = import ./pre-commit.nix {inherit lint pkgs rust;};
  commitMsg = import ./commit-msg.nix {inherit lint pkgs rust;};
  prePush = import ./pre-push.nix {inherit lint pkgs rust;};
in
  pkgs.mkShellNoCC {
    name = "nixos-config";
    packages = [
      pkgs.alejandra
      pkgs.clippy
      pkgs.deadnix
      pkgs.gitleaks
      pkgs.rustfmt
      pkgs.statix
      pkgs.stylua
      pkgs.treefmt
      lint
      preCommit
      commitMsg
      prePush
    ];
    shellHook = ''
      gitDir=$(git rev-parse --git-dir 2>/dev/null || true)
      if [ -n "$gitDir" ]; then
        mkdir -p "$gitDir/hooks"
        for pair in \
          "pre-commit:${getExe preCommit}" \
          "commit-msg:${getExe commitMsg}" \
          "pre-push:${getExe prePush}"; do
          name=''${pair%%:*}
          target=''${pair#*:}
          if [ "$(readlink "$gitDir/hooks/$name" 2>/dev/null)" != "$target" ]; then
            ln -sf "$target" "$gitDir/hooks/$name"
            echo "installed $name hook -> $target"
          fi
        done
      fi
    '';
  }
