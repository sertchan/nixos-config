{
  config,
  lib,
  ...
}: let
  inherit (lib.attrsets) mapAttrsToList;
  inherit (lib.options) mkOption;
  inherit (lib.strings) concatStrings;
  inherit (lib.types) attrsOf str;

  cfg = config.modules.style;
in {
  options.modules.style = {
    colors = mkOption {
      type = attrsOf str;
      default = {
        base = "#161616";
        foreground = "#f2f2f2";
        good = "#81df89";
        warning = "#eac66e";
        critical = "#ff9490";
      };
      description = "Shared palette colors (#rrggbb) used across multiple apps";
    };

    gtkColorDefinitions = mkOption {
      type = str;
      default = concatStrings (mapAttrsToList (name: value: "@define-color ${name} ${value};\n") cfg.colors);
      defaultText = "one @define-color line per entry in modules.style.colors";
      readOnly = true;
      description = "Generated @define-color lines for GTK3 apps like waybar and wofi";
    };
  };
}
