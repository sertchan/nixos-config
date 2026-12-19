{
  lint,
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;
in
  rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-pre-push";
    src = ./pre-push.rs;
    env = {
      LINT_BIN = getExe lint;
    };
  }
