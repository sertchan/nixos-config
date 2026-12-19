{osConfig, ...}: let
  signedUpgrade = osConfig.modules.services.signedUpgrade or {enable = false;};
  signingKey =
    if signedUpgrade.enable
    then signedUpgrade.fingerprint
    else "74D1EBA78DFCCE3A9E5933A425BB04A414B35B1C";
in {
  programs.git = {
    enable = true;

    settings.user = {
      name = "sertchan";
      email = "ardaseyhan@proton.me";
    };

    signing = {
      format = "openpgp";
      key = signingKey;
      signByDefault = true;
    };
  };
}
