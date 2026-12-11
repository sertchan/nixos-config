{
  documentation = {
    nixos.enable = false;
    doc.enable = false;
    info.enable = false;
  };

  services.journald.settings.Journal.SystemMaxUse = "500M";
}
