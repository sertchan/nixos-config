{osConfig, ...}: let
  inherit (builtins) readFile;
  inherit (osConfig.modules.style) gtkColorDefinitions;
in {
  imports = [./settings.nix];

  programs.wofi = {
    enable = true;
    style = gtkColorDefinitions + readFile ./style.css;
  };
}
