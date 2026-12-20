{pkgs, ...}: let
  inherit (pkgs.kdePackages) breeze breeze-icons;

  sansFont = "Adwaita Sans";
  widgetStyle = "Breeze";
  qtFont = family: size: "${family},${toString size},-1,5,50,0,0,0,0,0";
  interfaceFont = qtFont sansFont 11;
  ini = pkgs.formats.ini {};

  kdeglobals = pkgs.concatText "kdeglobals" [
    "${breeze}/share/color-schemes/BreezeDark.colors"
    (ini.generate "kdeglobals-extra" {
      KDE.widgetStyle = widgetStyle;
      Icons.Theme = "breeze-dark";
      General = {
        font = interfaceFont;
        menuFont = interfaceFont;
        toolBarFont = interfaceFont;
        smallestReadableFont = qtFont sansFont 9;
        fixed = qtFont "Adwaita Mono" 11;
      };
    })
  ];
in {
  qt = {
    enable = true;
    platformTheme = {
      name = "kde";
      package = with pkgs.kdePackages; [
        plasma-integration
        kio
      ];
    };
    style = {
      name = widgetStyle;
      package = [breeze];
    };
  };

  xdg.configFile."kdeglobals".source = kdeglobals;

  home = {
    packages = [breeze-icons];
    sessionVariables = {
      QT_AUTO_SCREEN_SCALE_FACTOR = "1";
      QT_QPA_PLATFORM = "wayland;xcb";
      QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
    };
  };
}
