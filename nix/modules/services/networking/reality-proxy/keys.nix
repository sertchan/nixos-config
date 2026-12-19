{
  config,
  lib,
  pkgs,
  rust,
  ...
}: let
  inherit (builtins) attrNames;
  inherit (lib.meta) getExe;
  inherit (lib.modules) mkIf;
  inherit (lib.strings) concatLines;

  cfg = config.modules.services.realityProxy;
  shared = import ./shared.nix {inherit config lib;};

  createSecrets = rust.mkRustTool {
    inherit pkgs;
    name = "sing-box-reality-keys";
    src = "networking/reality-proxy/keys.rs";
    env = {
      SING_BOX_BIN = getExe pkgs.sing-box;
      REALITY_SECRET_DIR = shared.secretDir;
      REALITY_CLIENTS = concatLines (attrNames cfg.users);
    };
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
