{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) makeBinPath;

  cfg = config.modules.services.signedUpgrade;

  harnessBin = rust.mkRustTool {
    inherit pkgs;
    name = "signed-upgrade-harness";
    src = "signed-upgrade/upgrade.rs";
    extraFlags = ["--cfg" "harness"];
  };

  baseTools = makeBinPath [pkgs.coreutils pkgs.gitMinimal pkgs.gnupg];

  runnerBin = rust.mkRustTool {
    inherit pkgs;
    name = "signed-upgrade-test-runner";
    src = "signed-upgrade/harness.rs";
    env = {
      HARNESS_BIN = getExe harnessBin;
      BASE_TOOLS = baseTools;
      HOST_NAME = cfg.host;
      GIT_BIN = getExe pkgs.gitMinimal;
      GPG_BIN = getExe pkgs.gnupg;
    };
  };

  upgradeCheck = pkgs.runCommand "signed-upgrade-test" {} ''
    export HOME=$TMPDIR
    ${getExe runnerBin}
    touch "$out"
  '';
in {
  config = mkIf cfg.enable {
    system = {
      build.signedUpgradeTest = upgradeCheck;
      checks = [upgradeCheck];
    };
  };
}
