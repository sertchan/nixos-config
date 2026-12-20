{
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;
  inherit (pkgs.lib.strings) makeBinPath;
in
  rust.mkRustTool {
    inherit pkgs;
    name = "treefmt-nixos-config";
    src = "repo/fmt.rs";
    env = {
      TREEFMT_BIN = getExe pkgs.treefmt;
      GIT_BIN = getExe pkgs.git;
      TREEFMT_CONFIG = "${./treefmt.toml}";
      TOOL_PATH = makeBinPath [
        pkgs.alejandra
        pkgs.git
        pkgs.rustfmt
        pkgs.stylua
        pkgs.taplo
      ];
    };
  }
