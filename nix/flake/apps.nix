{
  pkgs,
  packages,
}: let
  inherit (pkgs.lib.attrsets) mapAttrs;
  inherit (pkgs.lib.meta) getExe;

  mkApp = program: description: {
    type = "app";
    inherit program;
    meta.description = description;
  };

  mkTaskApp = name: description: let
    bin = pkgs.runCommand "nixos-task-${name}" {} ''
      mkdir -p $out/bin
      ln -s ${getExe packages.nixos-task} $out/bin/${name}
    '';
  in
    mkApp "${bin}/bin/${name}" description;

  taskApps = mapAttrs mkTaskApp {
    build = "Build the host configuration with nh";
    check = "Run nix flake check from the repository root";
    history = "Show system profile generation history";
    outdated = "Check flake.lock inputs for staleness";
    repl = "Open nix repl loaded with this flake";
    upgrade = "Activate the signed origin/main commit through signed-upgrade";
  };

  fhsEnv = let
    base = pkgs.appimageTools.defaultFhsEnvArgs;
  in
    pkgs.buildFHSEnv (
      base
      // {
        name = "fhs";
        targetPkgs = p:
          (base.targetPkgs p)
          ++ [
            p.ncurses
            p.pkg-config
          ];
        profile = "export FHS=1";
        runScript = "bash";
        extraOutputsToInstall = ["dev"];
      }
    );
in
  taskApps
  // {
    default = mkApp (getExe packages.nixos-task) "Run repository workflow tasks";
    eval-stats = mkApp (getExe packages.nixos-eval-stats) "Measure or compare Nix evaluation performance";
    fhs = mkApp (getExe fhsEnv) "Enter a temporary FHS environment for unpatched Linux binaries";
    lint = mkApp (getExe packages.nixos-lint) "Run nixos-lint repository checks";
    why = mkApp (getExe pkgs.nix-tree) "Inspect system closure dependencies with nix-tree";
  }
