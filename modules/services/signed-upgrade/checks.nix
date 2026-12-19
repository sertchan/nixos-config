{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) makeBinPath;

  cfg = config.modules.services.signedUpgrade;

  harnessBin =
    pkgs.runCommandLocal "signed-upgrade-harness" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "signed-upgrade-harness";
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 --cfg harness --check-cfg 'cfg(harness)' --check-cfg 'cfg(test)' -o "$out/bin/signed-upgrade-harness" ${./upgrade.rs}
    '';

  baseTools = makeBinPath [pkgs.coreutils pkgs.gitMinimal pkgs.gnupg];

  runnerBin =
    pkgs.runCommandLocal "signed-upgrade-test-runner" {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = "signed-upgrade-test-runner";

      HARNESS_BIN = getExe harnessBin;
      BASE_TOOLS = baseTools;
      HOST_NAME = cfg.host;
      GIT_BIN = getExe pkgs.gitMinimal;
      GPG_BIN = getExe pkgs.gnupg;
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 -o "$out/bin/signed-upgrade-test-runner" ${./harness.rs}
    '';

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
