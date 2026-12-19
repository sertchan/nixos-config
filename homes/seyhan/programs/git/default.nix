{osConfig, ...}: {
  programs.git = {
    enable = true;

    settings.user = {
      name = "sertchan";
      email = "ardaseyhan@proton.me";
    };

    signing = {
      key = osConfig.modules.services.signedUpgrade.fingerprint;
      signByDefault = true;
    };
  };
}
