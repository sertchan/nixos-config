{
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (builtins) map path toString;
  inherit (lib.filesystem) listFilesRecursive;
  inherit (lib.lists) any;
  inherit (lib.meta) getExe getExe';
  inherit (lib.strings) concatStringsSep hasSuffix toLower;

  imageSuffixes = [".jpg" ".jpeg" ".png" ".webp"];

  isImage = name: any (suffix: hasSuffix suffix (toLower name)) imageSuffixes;

  wallpaperDirectory = path {
    path = ./.;
    name = "wallpapers";
    filter = name: type: type == "directory" || (type == "regular" && isImage name);
  };

  wallpapers = map toString (listFilesRecursive wallpaperDirectory);

  wallpaperDaemon = rust.mkRustTool {
    inherit pkgs;
    name = "wallpaper-daemon";
    src = "desktop/wallpapers.rs";
    env = {
      AWWW = getExe pkgs.awww;
      AWWW_DAEMON = getExe' pkgs.awww "awww-daemon";
      WALLPAPERS = concatStringsSep "\n" wallpapers;
    };
  };
in {
  assertions = [
    {
      assertion = wallpapers != [];
      message = "nix/homes/seyhan/desktop/wallpapers holds no image. Add a jpg, jpeg, png or webp file there or in a subfolder";
    }
  ];

  home.packages = [wallpaperDaemon];
}
