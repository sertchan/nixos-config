{inputs}: let
  system = "x86_64-linux";
  pkgs = inputs.nixpkgs.legacyPackages.${system};
  rust = import ./rust.nix;
in {
  nixosConfigurations = import ../hosts {inherit inputs rust;};
  checks.${system} = import ./checks.nix {
    inherit inputs pkgs rust;
  };
  devShells.${system}.default = import ./shell.nix {inherit pkgs rust;};
  formatter.${system} = import ./fmt.nix {inherit pkgs rust;};
}
