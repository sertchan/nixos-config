{osConfig, ...}: let
  inherit (osConfig.modules.style) colors;

  criticalSurface = "#221616";
  dimmedText = "#a5a5a5";
in {
  services.mako = {
    enable = true;
    settings = {
      "on-button-left" = "dismiss";
      "on-button-middle" = "none";
      "on-button-right" = "dismiss-all";
      "on-touch" = "dismiss";
      actions = 1;
      anchor = "top-right";
      "default-timeout" = 5000;
      history = 1;
      "ignore-timeout" = 0;
      layer = "overlay";
      "max-visible" = 20;
      "text-alignment" = "left";
      font = "AdwaitaMono Nerd Font 11";
      width = 400;
      height = 250;
      "outer-margin" = "8";
      margin = "0";
      padding = "12,16";
      "border-size" = 2;
      "border-radius" = 12;
      icons = 1;
      "max-icon-size" = 64;
      "icon-location" = "left";
      "icon-border-radius" = 8;
      markup = 1;
      "background-color" = "${colors.base}e6";
      "text-color" = colors.foreground;
      "border-color" = "${colors.foreground}29";
      "progress-color" = "over ${colors.good}cc";
    };

    extraConfig = ''
      [urgency=low]
      background-color=${colors.base}b3
      text-color=${dimmedText}
      border-color=${colors.foreground}1a
      progress-color=over ${colors.warning}88

      [urgency=normal]
      background-color=${colors.base}e6
      text-color=${colors.foreground}
      border-color=${colors.foreground}29
      progress-color=over ${colors.good}cc

      [urgency=critical]
      background-color=${criticalSurface}e6
      text-color=${colors.foreground}
      border-color=${colors.critical}cc
      progress-color=over ${colors.critical}ff
    '';
  };
}
