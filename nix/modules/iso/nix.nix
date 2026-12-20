{
  nix = {
    channel.enable = false;
    settings = {
      accept-flake-config = false;
      auto-optimise-store = false;
      experimental-features = [
        "flakes"
        "nix-command"
      ];
      flake-registry = "";
      http-connections = 50;
      log-lines = 50;
      warn-dirty = false;
    };
  };
}
