{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.strings) makeBinPath;
  inherit (lib.types) ints path str strMatching;

  cfg = config.modules.services.signedUpgrade;
  unit = "signed-upgrade";
  networkOnline = "network-online.target";
  stateDir = "/var/lib/${unit}";
  switchKillGrace = 30;
  resolverAttempts = 12;
  resolverRetrySeconds = 5;

  toolPath = makeBinPath [
    pkgs.coreutils
    pkgs.bind.dnsutils
    pkgs.gitMinimal
    pkgs.gnupg
    pkgs.systemd
    config.nix.package
    config.system.build.nixos-rebuild
  ];

  upgrade = rust.mkRustTool {
    inherit pkgs;
    name = unit;
    src = "signed-upgrade/upgrade.rs";
    env = {
      SU_UNIT = unit;
      SU_STATE_DIR = stateDir;
      SU_REPOSITORY = cfg.repository;
      SU_BRANCH = cfg.branch;
      SU_HOST = cfg.host;
      SU_FINGERPRINT = cfg.fingerprint;
      SU_KEY_PATH = "${cfg.key}";
      SU_RESOLVER_PROBE = cfg.resolverProbe;
      SU_SWITCH_TIMEOUT = toString cfg.switchTimeout;
      SU_KILL_GRACE = toString switchKillGrace;
      SU_ATTEMPTS = toString resolverAttempts;
      SU_RETRY_SECS = toString resolverRetrySeconds;
      SU_TOOL_PATH = toolPath;
    };
  };
in {
  options.modules.services.signedUpgrade = {
    enable = mkEnableOption "auto-upgrades from GPG-signed commits";

    repository = mkOption {
      type = str;
      description = "Git URL of the config repo";
    };

    branch = mkOption {
      type = str;
      default = "main";
      description = "Branch to pull and build";
    };

    host = mkOption {
      type = str;
      default = config.networking.hostName;
      defaultText = literalExpression "config.networking.hostName";
      description = "nixosConfigurations host attribute to build";
    };

    fingerprint = mkOption {
      type = strMatching "[0-9A-F]{40}";
      description = "40-char GPG primary key fingerprint required on HEAD";
    };

    key = mkOption {
      type = path;
      default = ./owner.asc;
      description = "Public key file imported into a temp keyring for verification";
    };

    switchTimeout = mkOption {
      type = ints.positive;
      default = 300;
      description = "Max seconds to wait for nixos-rebuild switch before killing it and rolling back";
    };

    resolverProbe = mkOption {
      type = str;
      default = "example.com";
      description = "Domain queried with a random subdomain after switching (rolls back if DNS stops answering)";
    };

    operator = mkOption {
      type = str;
      default = config.modules.system.mainUser;
      defaultText = literalExpression "config.modules.system.mainUser";
      description = "User allowed to start signed-upgrade via polkit without a password";
    };

    dates = mkOption {
      type = str;
      default = "04:40";
      description = "systemd OnCalendar schedule for daily upgrade checks";
    };
  };

  config = mkIf cfg.enable {
    system.build.signedUpgrade = upgrade;

    assertions = [
      {
        assertion = config.users.users ? ${cfg.operator};
        message = "modules.services.signedUpgrade.operator (${cfg.operator}) does not exist";
      }
    ];

    systemd = {
      services.${unit} = {
        description = "Upgrade to latest GPG-signed config commit";
        restartIfChanged = false;
        stopIfChanged = false;
        unitConfig.X-StopOnRemoval = false;
        environment = {
          HOME = "/root";
          NIX_REMOTE = "daemon";
        };
        serviceConfig = {
          Type = "oneshot";
          ExecStart = getExe upgrade;
          StateDirectory = unit;
          StateDirectoryMode = "0700";
          UMask = "0077";
          KeyringMode = "private";
          LockPersonality = true;
          ProtectClock = true;
          ProtectHostname = true;
          ProtectKernelLogs = true;
          RestrictAddressFamilies = "AF_UNIX AF_INET AF_INET6 AF_NETLINK";
          RestrictRealtime = true;
          SystemCallArchitectures = "native";
        };
        startAt = cfg.dates;
        after = [networkOnline];
        wants = [networkOnline];
      };

      timers.${unit}.timerConfig.Persistent = true;
    };

    security.polkit = {
      enable = true;
      extraConfig = ''
        polkit.addRule(function (action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" &&
              action.lookup("unit") == "${unit}.service" &&
              action.lookup("verb") == "start" &&
              subject.user == "${cfg.operator}") {
            return polkit.Result.YES;
          }
        });
      '';
    };
  };
}
