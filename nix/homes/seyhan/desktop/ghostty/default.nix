{
  osConfig,
  lib,
  ...
}: let
  inherit (lib.strings) removePrefix;

  inherit (osConfig.modules.style) colors;

  windowPadding = 8;
in {
  programs.ghostty = {
    enable = true;
    settings = {
      background-opacity = 1.00;
      font-size = 12;
      font-family = "AdwaitaMono Nerd Font";
      window-padding-x = windowPadding;
      window-padding-y = windowPadding;
      window-padding-balance = true;
      window-padding-color = "extend";
      shell-integration-features = "ssh-env";
      background = removePrefix "#" colors.base;
      foreground = "d5d9d5";
      selection-background = "2d4f67";
      selection-foreground = "e0d8b0";
      palette = [
        "0=#0c0b0b"
        "1=#e7928b"
        "2=#a0b78e"
        "3=#c9b384"
        "4=#90b6c8"
        "5=#bba5c5"
        "6=#90b9b5"
        "7=#d5cda4"
        "8=#a6a69c"
        "9=#ff9295"
        "10=#9ccf9c"
        "11=#ebc783"
        "12=#8bcce6"
        "13=#c3b4e8"
        "14=#8ecec2"
        "15=#d5d9d5"
        "16=#ffa974"
        "17=#ff8d8b"
      ];
    };
  };
}
