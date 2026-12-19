{
  osConfig,
  pkgs,
  ...
}: let
  inherit (builtins) readFile;

  wofiToggle = pkgs.writeShellApplication {
    name = "wofi-toggle";
    runtimeInputs = [
      pkgs.wofi
      pkgs.procps
    ];
    text = readFile ./wofi-toggle.sh;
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
