{
  lint,
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;
in
  rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-commit-msg";
    src = "repo/commit-msg.rs";
    env = {
      LINT_BIN = getExe lint;
    };
  }
