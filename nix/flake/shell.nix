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
    packages = [
      pkgs.alejandra
      pkgs.clippy
      pkgs.deadnix
      pkgs.gitleaks
      pkgs.rustfmt
      pkgs.statix
      pkgs.stylua
      pkgs.treefmt
      pkgs.typos
      lint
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
