{pkgs}: let
  inherit (pkgs.lib.meta) getExe;
in
  pkgs.runCommandLocal "nixos-config-pre-commit" {
    nativeBuildInputs = [pkgs.gcc pkgs.rustc];
    meta.mainProgram = "nixos-config-pre-commit";

    GIT_BIN = getExe pkgs.git;
    ALEJANDRA_BIN = getExe pkgs.alejandra;
    STATIX_BIN = getExe pkgs.statix;
    DEADNIX_BIN = getExe pkgs.deadnix;
    RUSTFMT_BIN = getExe pkgs.rustfmt;
    SHELLCHECK_BIN = getExe pkgs.shellcheck;
    STYLUA_BIN = getExe pkgs.stylua;
  } ''
    mkdir -p "$out/bin"
    rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/nixos-config-pre-commit" ${./pre-commit.rs}
  ''
