{pkgs}: let
  inherit (pkgs.lib.meta) getExe;
  inherit (pkgs.lib.strings) makeBinPath;
in
  pkgs.runCommandLocal "treefmt-nixos-config" {
    nativeBuildInputs = [pkgs.gcc pkgs.rustc];
    meta.mainProgram = "treefmt-nixos-config";

    TREEFMT_BIN = getExe pkgs.treefmt;
    GIT_BIN = getExe pkgs.git;
    TREEFMT_CONFIG = "${../treefmt.toml}";
    TOOL_PATH = makeBinPath [
      pkgs.alejandra
      pkgs.git
      pkgs.rustfmt
      pkgs.stylua
    ];
  } ''
    mkdir -p "$out/bin"
    rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/treefmt-nixos-config" ${./fmt.rs}
  ''
