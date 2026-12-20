{inputs}: let
  system = "x86_64-linux";
  pkgs = inputs.nixpkgs.legacyPackages.${system};
  rust = import ./flake/rust.nix;
  packages = import ./flake/packages.nix {inherit pkgs rust;};
in {
  nixosConfigurations = import ./hosts {inherit inputs rust;};
  nixosModules = import ./flake/modules.nix {inherit rust;};
  packages.${system} = packages;
  apps.${system} = import ./flake/apps.nix {inherit pkgs packages;};
  checks.${system} = import ./flake/checks.nix {inherit inputs pkgs rust;};
  devShells.${system}.default = import ./flake/shell.nix {inherit pkgs packages rust;};
  formatter.${system} = import ./flake/fmt.nix {inherit pkgs rust;};
}
