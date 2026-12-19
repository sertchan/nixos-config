{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.options) literalExpression mkEnableOption mkOption;
  inherit (lib.types) ints path str strMatching;

  cfg = config.modules.services.signedUpgrade;
  unit = "signed-upgrade";
  networkOnline = "network-online.target";
  stateDir = "/var/lib/${unit}";
  switchKillGrace = 30;
  resolverAttempts = 12;
  resolverRetrySeconds = 5;

  upgrade = pkgs.writeShellApplication {
    name = unit;
    runtimeInputs = [
      pkgs.coreutils
      pkgs.bind.dnsutils
      pkgs.gitMinimal
      pkgs.gnupg
      pkgs.gnused
      config.nix.package
      config.system.build.nixos-rebuild
    ];
    text = ''
      repository=${stateDir}/repository
      deployed=${stateDir}/deployed
      branch="${cfg.branch}"
      expected=${cfg.fingerprint}
      attempts=${toString resolverAttempts}
      retry=${toString resolverRetrySeconds}

      resolves() {
        probe="${unit}-$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n').${cfg.resolverProbe}"
        for _ in $(seq "$attempts"); do
          status=$(dig +time=5 +tries=1 "$probe" A 2>/dev/null | sed -n 's/.*status: \([A-Z]*\).*/\1/p' || true)
          case "$status" in
            NOERROR | NXDOMAIN) return 0 ;;
          esac
          sleep "$retry"
        done
        return 1
      }

      restore() {
        echo "$1, returning to $before"
        nix-env --profile /nix/var/nix/profiles/system --set "$before"
        "$before/bin/switch-to-configuration" switch
        exit 1
      }

      if [ ! -d "$repository/.git" ]; then
        git -c core.hooksPath=/dev/null clone --quiet --no-checkout "${cfg.repository}" "$repository"
      else
        git -C "$repository" remote set-url origin "${cfg.repository}"
      fi
      git -C "$repository" -c core.hooksPath=/dev/null fetch --quiet --force origin "+refs/heads/$branch:refs/remotes/origin/$branch"
      rev=$(git -C "$repository" rev-parse --verify "refs/remotes/origin/$branch^{commit}")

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
      git -C "$repository" -c core.hooksPath=/dev/null clean -ffdx --quiet
      cd ${stateDir}
      nixos-rebuild build --flake "$repository#${cfg.host}"

      before=$(readlink -f /run/current-system)
      if ! timeout --kill-after=${toString switchKillGrace} ${toString cfg.switchTimeout} nixos-rebuild switch --flake "$repository#${cfg.host}"; then
        restore "switch to $rev failed"
      fi
      if ! resolves; then
        restore "$rev switched but the system resolver answers no lookups"
      fi
      printf '%s\n' "$rev" >"$deployed.tmp"
      mv -Tf "$deployed.tmp" "$deployed"
      echo "switched to $rev"
    '';
  };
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
