{
  osConfig,
  pkgs,
  ...
}: let
  signedUpgrade = osConfig.modules.services.signedUpgrade or {enable = false;};
  signingKey =
    if signedUpgrade.enable
    then signedUpgrade.fingerprint
    else "74D1EBA78DFCCE3A9E5933A425BB04A414B35B1C";
in {
  programs = {
    git = {
      enable = true;
      package = pkgs.gitMinimal;

      ignores = [
        "*~"
        "*.swp"
        ".direnv/"
        ".DS_Store"
        "result"
        "result-*"
        "target/"
      ];

      settings = {
        user = {
          name = "sertchan";
          email = "ardaseyhan@proton.me";
        };
        init.defaultBranch = "main";
        branch = {
          autosetupmerge = "true";
          sort = "-committerdate";
        };
        commit.verbose = true;
        diff = {
          algorithm = "histogram";
          colorMoved = "plain";
          mnemonicPrefix = true;
        };
        fetch = {
          fsckObjects = true;
          prune = true;
        };
        merge.conflictStyle = "zdiff3";
        pull.ff = "only";
        push.autoSetupRemote = true;
        rebase = {
          autoSquash = true;
          autoStash = true;
          updateRefs = true;
        };
        receive.fsckObjects = true;
        rerere = {
          autoUpdate = true;
          enabled = true;
        };
        transfer.fsckObjects = true;
      };

      signing = {
        format = "openpgp";
        key = signingKey;
        signByDefault = true;
      };
    };

    delta = {
      enable = true;
      enableGitIntegration = true;
      options = {
        line-numbers = true;
        navigate = true;
      };
    };
  };
}
