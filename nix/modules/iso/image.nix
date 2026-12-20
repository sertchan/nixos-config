{
  config,
  inputs ? {},
  lib,
  pkgs,
  ...
}: let
  inherit (lib.lists) optionals;
  inherit (lib.modules) mkImageMediaOverride;
  inherit (lib.sources) cleanSource;
  inherit (lib.strings) toUpper;

  rev =
    if inputs ? self
    then inputs.self.shortRev or inputs.self.dirtyShortRev or "dirty"
    else "local";

  arch = pkgs.stdenv.hostPlatform.uname.processor;
  label = "${config.networking.hostName}-${config.system.nixos.release}-${rev}-${arch}";
in {
  image.fileName = mkImageMediaOverride "${label}.iso";

  isoImage = {
    volumeID = mkImageMediaOverride (toUpper (builtins.substring 0 32 label));
    appendToMenuLabel = "";
    edition = mkImageMediaOverride "";
    squashfsCompression = "zstd -Xcompression-level 15";
    contents = optionals (inputs ? self) [
      {
        source = cleanSource inputs.self;
        target = "/flake";
      }
    ];
  };
}
