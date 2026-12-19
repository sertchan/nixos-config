{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;
in
  rust.mkRustTool {
    inherit pkgs;
    name = "nixos-lint";
    src = "repo/lint.rs";
    useJson = true;
    env = {
      GIT_BIN = getExe pkgs.gitMinimal;
    };
  }
