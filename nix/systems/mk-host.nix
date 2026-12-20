{
  inputs,
  freePkgsFor,
  pkgsFor,
  rust,
}: let
  inherit (builtins) concatLists pathExists;
  inherit (inputs.nixpkgs.lib) nixosSystem;
  inherit (inputs.nixpkgs.lib.lists) optional;
  inherit (inputs.nixpkgs.lib.modules) mkDefault;
in
  name: {
    system ? "x86_64-linux",
    allowUnfree ? false,
    layers ? [],
  }: let
    hostDir = ./. + "/${name}";
    pkgs =
      (
        if allowUnfree
        then pkgsFor
        else freePkgsFor
      ).${
        system
      };
  in
    nixosSystem {
      specialArgs = {inherit inputs rust;};
      modules =
        [
          inputs.nixpkgs.nixosModules.readOnlyPkgs
          {
            key = "nixos-config:host-meta";
            _file = __curPos.file;
            networking.hostName = mkDefault name;
            nixpkgs.pkgs = pkgs;
          }
        ]
        ++ concatLists layers
        ++ optional (pathExists hostDir) hostDir;
    }
