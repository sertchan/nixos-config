{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (builtins) attrNames;
  inherit (lib.strings) escapeShellArgs;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  createSecrets = pkgs.writeShellApplication {
    name = "sing-box-reality-keys";
    runtimeInputs = with pkgs; [coreutils gnused sing-box];
    text = ''
      dir=${shared.secretDir}
      umask 077
      mkdir -p "$dir/users"

      if [ ! -s "$dir/private_key" ] || [ ! -s "$dir/public_key" ]; then
        pair=$(sing-box generate reality-keypair)
        printf '%s\n' "$pair" | sed -n 's/^PrivateKey: //p' >"$dir/private_key.new"
        printf '%s\n' "$pair" | sed -n 's/^PublicKey: //p' >"$dir/public_key.new"
        mv -f "$dir/private_key.new" "$dir/private_key"
        mv -f "$dir/public_key.new" "$dir/public_key"
      fi

      if [ ! -s "$dir/short_id" ]; then
        sing-box generate rand --hex 8 >"$dir/short_id.new"
        mv -f "$dir/short_id.new" "$dir/short_id"
      fi

      clients=(${escapeShellArgs (attrNames cfg.users)})
      declare -A wanted=()
      for name in "''${clients[@]}"; do
        wanted[$name]=1
        [ -s "$dir/users/$name" ] && continue
        sing-box generate uuid >"$dir/users/$name.new"
        mv -f "$dir/users/$name.new" "$dir/users/$name"
      done

      for file in "$dir"/users/*; do
        [ -e "$file" ] || continue
        [ -n "''${wanted["$(basename "$file")"]:-}" ] || rm -f "$file"
      done
    '';
  };
in
  mkIf cfg.enable {
    systemd.services.sing-box-reality-keys = {
      description = "Create the Reality key pair, short id and client UUIDs";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = shared.user;
        Group = shared.group;
        ExecStart = getExe createSecrets;
        StateDirectory = "sing-box";
        StateDirectoryMode = "0700";
        CapabilityBoundingSet = "";
        DevicePolicy = "closed";
        ExecPaths = ["/nix/store"];
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        NoExecPaths = ["/"];
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateNetwork = true;
        PrivateTmp = true;
        PrivateUsers = true;
        ProcSubset = "pid";
        ProtectProc = "invisible";
        ProtectClock = true;
        ProtectControlGroups = true;
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectSystem = "strict";
        RemoveIPC = true;
        RestrictAddressFamilies = "AF_UNIX";
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = ["@system-service" "~@privileged @resources"];
        UMask = "0077";
      };
    };
  }
