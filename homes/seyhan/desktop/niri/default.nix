{pkgs, ...}: let
  inherit (builtins) readFile;

  wofiToggle = pkgs.writeShellApplication {
    name = "wofi-toggle";
    runtimeInputs = [
      pkgs.wofi
      pkgs.procps
    ];
    text = readFile ./wofi-toggle.sh;
  };
in {
  home.packages = [wofiToggle];
  xdg.configFile."niri".source = ./config;
}
