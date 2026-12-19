{
  lint,
  pkgs,
  rust,
}: let
  inherit (pkgs.lib.meta) getExe;
in
  rust.mkRustTool {
    inherit pkgs;
    name = "nixos-config-pre-commit";
    src = ./pre-commit.rs;
    env = {
      GIT_BIN = getExe pkgs.gitMinimal;
      ALEJANDRA_BIN = getExe pkgs.alejandra;
      STATIX_BIN = getExe pkgs.statix;
      DEADNIX_BIN = getExe pkgs.deadnix;
      RUSTFMT_BIN = getExe pkgs.rustfmt;
      STYLUA_BIN = getExe pkgs.stylua;
      LINT_BIN = getExe lint;
      GITLEAKS_BIN = getExe pkgs.gitleaks;
    };
  }
