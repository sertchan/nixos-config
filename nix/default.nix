{inputs}: let
  system = "x86_64-linux";
  pkgs = inputs.nixpkgs.legacyPackages.${system};
  rust = import ./flake/rust.nix;
in {
  nixosConfigurations = import ./hosts {inherit inputs rust;};
  checks.${system} = import ./flake/checks.nix {inherit inputs pkgs rust;};
  devShells.${system}.default = import ./flake/shell.nix {inherit pkgs rust;};
  formatter.${system} = import ./flake/fmt.nix {inherit pkgs rust;};
}
