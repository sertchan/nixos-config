{
  lib,
  osConfig,
  pkgs,
  rust,
  ...
}: let
  inherit (lib.meta) getExe getExe';

  wofiToggle = rust.mkRustTool {
    inherit pkgs;
    name = "wofi-toggle";
    src = "desktop/wofi-toggle.rs";
    env = {
      PKILL_BIN = getExe' pkgs.procps "pkill";
      WOFI_BIN = getExe pkgs.wofi;
    };
  };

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
