{
  lib,
  osConfig,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe getExe';

  wofiToggle =
    pkgs.runCommandLocal "wofi-toggle" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "wofi-toggle";

      PKILL_BIN = getExe' pkgs.procps "pkill";
      WOFI_BIN = getExe pkgs.wofi;
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/wofi-toggle" ${./wofi-toggle.rs}
    '';

  outputsFile = pkgs.writeTextFile {
    name = "niri-outputs";
    destination = "/outputs.kdl";
    text = osConfig.modules.device.outputs;
  };

  niriConfig = pkgs.symlinkJoin {
    name = "niri-config";
    paths = [./config outputsFile];
  };
in {
  home.packages = [wofiToggle];
  xdg.configFile."niri".source = niriConfig;
}
