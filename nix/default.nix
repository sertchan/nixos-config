{inputs}: let
  inherit (inputs.nixpkgs) lib;
  inherit (lib.attrsets) genAttrs mapAttrs;

  systems = [
    "x86_64-linux"
    "aarch64-linux"
  ];

  mkPkgs = allowUnfree:
    genAttrs systems (
      system:
        import inputs.nixpkgs {
          inherit system;
          config = {
            inherit allowUnfree;
            allowAliases = false;
            allowBroken = false;
            allowUnsupportedSystem = false;
            permittedInsecurePackages = [];
          };
        }
    );

  pkgsFor = mkPkgs true;
  freePkgsFor = mkPkgs false;
  forEachSystem = fn: mapAttrs (_: fn) freePkgsFor;

  rust = import ./flake/rust.nix;
  packagesFor = forEachSystem (pkgs: import ./flake/packages.nix {inherit pkgs rust;});
in {
  nixosConfigurations = import ./systems {inherit inputs freePkgsFor pkgsFor rust;};
  nixosModules = import ./flake/modules.nix {inherit inputs rust;};
  packages = packagesFor;
  apps =
    mapAttrs (system: pkgs:
      import ./flake/apps.nix {
        inherit pkgs;
        packages = packagesFor.${system};
      })
    freePkgsFor;
  checks = forEachSystem (pkgs: import ./flake/checks.nix {inherit inputs pkgs rust;});
  devShells =
    mapAttrs (system: pkgs: {
      default = import ./flake/shell.nix {
        inherit pkgs rust;
        packages = packagesFor.${system};
      };
    })
    freePkgsFor;
  formatter = forEachSystem (pkgs: import ./flake/fmt.nix {inherit pkgs rust;});
}
