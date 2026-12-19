{
  config,
  lib,
  pkgs,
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

  upgrade =
    pkgs.runCommandLocal unit {
      nativeBuildInputs = [pkgs.gcc pkgs.rustc];
      meta.mainProgram = unit;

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
    } ''
      mkdir -p "$out/bin"
      rustc -O -D warnings -C strip=symbols --edition 2021 --check-cfg 'cfg(harness)' --check-cfg 'cfg(test)' -o "$out/bin/${unit}" ${./upgrade.rs}
    '';
in {
  options.modules.services.signedUpgrade = {
    enable = mkEnableOption "switching to the newest signed commit of the configuration repository";

    repository = mkOption {
      type = str;
      description = "Git URL of the configuration repository that the service clones as root";
    };

    branch = mkOption {
      type = str;
      default = "main";
      description = "Branch whose head commit the service builds and switches to";
    };

    host = mkOption {
      type = str;
      default = config.networking.hostName;
      defaultText = literalExpression "config.networking.hostName";
      description = "Attribute under nixosConfigurations that the service builds";
    };

    fingerprint = mkOption {
      type = strMatching "[0-9A-F]{40}";
      description = "Primary key fingerprint that must sign the head commit. Any other signer stops the switch";
    };

    key = mkOption {
      type = path;
      default = ./owner.asc;
      description = "Public key file imported into a temporary keyring to check the signature";
    };

    switchTimeout = mkOption {
      type = ints.positive;
      default = 300;
      description = ''
        Seconds the switch may take before it is stopped and the previous system is restored

        A unit caught in a restart loop holds its start job open, and without a limit the
        switch waits on it forever and the rollback never runs
      '';
    };

    resolverProbe = mkOption {
      type = str;
      default = "example.com";
      description = ''
        Domain under which a random name is looked up after the switch, through the
        system resolver

        Any answer, a missing name included, proves resolution reaches the internet. No
        answer means the new system could not even fetch its own fix, so the previous one
        is restored
      '';
    };

    operator = mkOption {
      type = str;
      default = config.modules.system.mainUser;
      defaultText = literalExpression "config.modules.system.mainUser";
      description = "User that may start the service through polkit without a password. The user cannot pass arguments to it";
    };

    dates = mkOption {
      type = str;
      default = "04:40";
      description = "systemd calendar time of the daily run, so the system follows the signed head without a trigger";
    };
  };

  config = mkIf cfg.enable {
    system.build.signedUpgrade = upgrade;

    assertions = [
      {
        assertion = config.users.users ? ${cfg.operator};
        message = "modules.services.signedUpgrade.operator names ${cfg.operator}, which is not a user. Set it to an existing user";
      }
    ];

    systemd = {
      services.${unit} = {
        description = "Switch to the newest signed commit of the configuration repository";
        restartIfChanged = false;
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
