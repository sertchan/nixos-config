{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib) types;

  cfg = config.modules.services.signedUpgrade;
  unit = "signed-upgrade";
  stateDir = "/var/lib/${unit}";
  switchKillGrace = 30;

  upgrade = pkgs.writeShellApplication {
    name = unit;
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gitMinimal
      pkgs.gnupg
      config.nix.package
      config.system.build.nixos-rebuild
    ];
    text = ''
      repository=${stateDir}/repository
      deployed=${stateDir}/deployed
      branch="${cfg.branch}"
      expected=${cfg.fingerprint}

      if [ ! -d "$repository/.git" ]; then
        git -c core.hooksPath=/dev/null clone --quiet --no-checkout "${cfg.repository}" "$repository"
      fi
      git -C "$repository" -c core.hooksPath=/dev/null fetch --quiet --force origin "+refs/heads/$branch:refs/remotes/origin/$branch"
      rev=$(git -C "$repository" rev-parse "refs/remotes/origin/$branch")

      GNUPGHOME=$(mktemp -d)
      export GNUPGHOME
      trap 'rm -rf "$GNUPGHOME" "${stateDir}/result"' EXIT
      gpg --batch --quiet --import "${cfg.key}"

      status=$(git -C "$repository" log -1 --format=%G? "$rev")
      signer=$(git -C "$repository" log -1 --format=%GP "$rev")
      case "$status" in
        G | U) ;;
        *)
          echo "refusing $rev: signature status $status, a good signature is needed"
          exit 1
          ;;
      esac
      if [ "$signer" != "$expected" ]; then
        echo "refusing $rev: signed by $signer, expected $expected"
        exit 1
      fi

      if [ -s "$deployed" ]; then
        last=$(cat "$deployed")
        if [ "$last" = "$rev" ]; then
          echo "already on $rev"
          exit 0
        fi
        if ! git -C "$repository" merge-base --is-ancestor "$last" "$rev"; then
          echo "refusing $rev: it does not descend from the deployed $last"
          exit 1
        fi
      fi

      git -C "$repository" -c core.hooksPath=/dev/null -c advice.detachedHead=false checkout --quiet --force --detach "$rev"
      cd ${stateDir}
      nixos-rebuild build --flake "$repository#${cfg.host}"

      before=$(readlink -f /run/current-system)
      if ! timeout --kill-after=${toString switchKillGrace} ${toString cfg.switchTimeout} nixos-rebuild switch --flake "$repository#${cfg.host}"; then
        echo "switch to $rev failed, returning to $before"
        nix-env --profile /nix/var/nix/profiles/system --set "$before"
        "$before/bin/switch-to-configuration" switch
        exit 1
      fi
      echo "$rev" >"$deployed"
      echo "switched to $rev"
    '';
  };
in {
  options.modules.services.signedUpgrade = {
    enable = mkEnableOption "switching to the newest signed commit of the configuration repository";

    repository = mkOption {
      type = types.str;
      description = "Git URL of the configuration repository that the service clones as root";
    };

    branch = mkOption {
      type = types.str;
      default = "main";
      description = "Branch whose head commit the service builds and switches to";
    };

    host = mkOption {
      type = types.str;
      default = config.networking.hostName;
      defaultText = literalExpression "config.networking.hostName";
      description = "Attribute under nixosConfigurations that the service builds";
    };

    fingerprint = mkOption {
      type = types.strMatching "[0-9A-F]{40}";
      description = "Primary key fingerprint that must sign the head commit. Any other signer stops the switch";
    };

    key = mkOption {
      type = types.path;
      default = ./owner.asc;
      description = "Public key file imported into a temporary keyring to check the signature";
    };

    switchTimeout = mkOption {
      type = types.ints.positive;
      default = 300;
      description = ''
        Seconds the switch may take before it is stopped and the previous system is restored

        A unit caught in a restart loop holds its start job open, and without a limit the
        switch waits on it forever and the rollback never runs
      '';
    };

    operator = mkOption {
      type = types.str;
      description = "User that may start the service through polkit without a password. The user cannot pass arguments to it";
    };

    dates = mkOption {
      type = types.str;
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
        after = ["network-online.target"];
        wants = ["network-online.target"];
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
