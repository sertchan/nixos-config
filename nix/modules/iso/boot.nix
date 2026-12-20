{lib, ...}: let
  inherit (lib.modules) mkAfter mkForce;
in {
  boot = {
    kernelParams = mkAfter [
      "noquiet"
      "toram"
    ];
    swraid.enable = mkForce false;
  };
}
