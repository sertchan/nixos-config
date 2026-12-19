{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  inherit (lib.attrsets) optionalAttrs;

  ipv4Only = osConfig.modules.services.ipv4Only.enable or false;

  enablePref = {
    Value = true;
    Status = "default";
  };

  hideFullscreenNotice = ''
    defaultPref("full-screen-api.warning.timeout", 0);
  '';

  setDefaultZoom = ''
    try {
      Components.classes["@mozilla.org/content-pref/service;1"]
        .getService(Components.interfaces.nsIContentPrefService2)
        .setGlobal(
          "browser.content.full-zoom",
          1.1,
          Components.utils.createLoadContext()
        );
    } catch (e) {}
  '';
in {
  programs.firefox = {
    enable = true;
    configPath = "${config.xdg.configHome}/mozilla/firefox";
    package = pkgs.firefox.override {extraPrefs = hideFullscreenNotice + setDefaultZoom;};

    policies = {
      AppAutoUpdate = false;
      DontCheckDefaultBrowser = true;
      HardwareAcceleration = true;
      EncryptedMediaExtensions.Enabled = true;
      DefaultDownloadDirectory = config.xdg.userDirs.download;
      Preferences =
        {
          "network.http.http3.enable" = enablePref;
          "network.http.http3.enable_0rtt" = enablePref;
          "security.tls.enable_0rtt_data" = enablePref;
        }
        // optionalAttrs ipv4Only {
          "network.dns.disableIPv6" = enablePref;
        };
    };
  };
}
