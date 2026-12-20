{
  pkgs,
  packages,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;

  inherit (import ./hooks.nix {inherit pkgs rust;}) lint preCommit commitMsg prePush;
in
  pkgs.mkShellNoCC {
    name = "nixos-config";
    env.DIRENV_LOG_FORMAT = "";
    packages = [
      pkgs.age
      pkgs.alejandra
      pkgs.clippy
      pkgs.deadnix
      pkgs.gitleaks
      pkgs.rustfmt
      pkgs.sops
      pkgs.statix
      pkgs.stylua
      pkgs.taplo
      pkgs.treefmt
      pkgs.typos
      lint
      packages.nixos-eval-stats
      packages.nixos-task
      preCommit
      commitMsg
      prePush
    ];
    shellHook = ''
      ${getExe lint} install-hooks \
        "pre-commit=${getExe preCommit}" \
        "commit-msg=${getExe commitMsg}" \
        "pre-push=${getExe prePush}"
    '';
  }
