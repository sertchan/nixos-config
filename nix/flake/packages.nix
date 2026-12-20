{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe getExe';

  inherit (import ./hooks.nix {inherit pkgs rust;}) lint;

  evalStats = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-eval-stats";
    src = "repo/eval-stats.rs";
    useJson = true;
    env = {
      NIX_BIN = getExe' pkgs.nix "nix";
    };
  };

  task = rust.mkRustTool {
    inherit pkgs;
    name = "nixos-task";
    src = "repo/task.rs";
    env = {
      GIT_BIN = getExe pkgs.gitMinimal;
      LINT_BIN = getExe lint;
      NH_BIN = getExe pkgs.nh;
      NIX_BIN = getExe' pkgs.nix "nix";
      SYSTEMCTL_BIN = getExe' pkgs.systemd "systemctl";
    };
  };
in {
  default = task;
  nixos-eval-stats = evalStats;
  nixos-lint = lint;
  nixos-task = task;
}
