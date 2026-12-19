{
  config,
  lib,
}: let
  inherit (builtins) baseNameOf filter isPath map;
  inherit (lib.attrsets) attrValues;
  inherit (lib.modules) mkForce;
  inherit (lib.strings) escapeShellArgs hasPrefix;

  zapret2 = config.services.zapret2;

  user = config.users.users.zapret.name;
  group = config.users.groups.zapret.name;

  stateDirectory = "zapret";
  stateDir = "/var/lib/${stateDirectory}";
  networksDir = "${stateDir}/networks";
  currentDir = "${stateDir}/current";
  activityDir = "${stateDir}/by-activity";
  offlineNetwork = "_offline";
  nameFile = "name";
  addedIndex = "added.tsv";

  desyncCapabilities = "CAP_NET_ADMIN CAP_NET_RAW";
  nfqwsTasks = 8;
  nfqwsMemoryCeiling = "64M";

  fakeTtlFallback = "3";
  fakeAutoTtl = "-1,3-20";
  fakeTtlOptions = {
    ipv4 = "ip_ttl=${fakeTtlFallback}:ip_autottl=${fakeAutoTtl}";
    ipv6 = "ip6_ttl=${fakeTtlFallback}:ip6_autottl=${fakeAutoTtl}";
  };

  luaFile = file:
    if isPath file || hasPrefix "/" file
    then file
    else "${zapret2.package}/share/zapret2/lua/${file}.lua";

  hostlistNames =
    map (profile: baseNameOf profile.hosts.autodetect.file)
    (filter (profile: profile.hosts.autodetect.enable) (attrValues zapret2.profiles));
in {
  inherit fakeTtlOptions;

  packetFilter = direction:
    if zapret2.firewall.maxPackets == null
    then "ct direction ${direction}"
    else "ct ${direction} packets $PKT";

  inherit
    stateDirectory
    stateDir
    networksDir
    currentDir
    activityDir
    offlineNetwork
    nameFile
    addedIndex
    hostlistNames
    user
    group
    ;

  debugLog = "${currentDir}/debug.log";

  retentionDays = 30;
  idleDays = 90;
  cleanupSchedule = "*-*-* 08,20:00:00";

  splitQueue = zapret2.firewall.queue + 1;
  splitCompletedMark = "0x20000000";
  stellaConnectionMark = "0x08000000";

  strategy = ./lua/strategy.lua;
  strategyTest = ./lua/strategy-test.lua;
  luaInit = map (file: "--lua-init=@${luaFile file}") zapret2.files;

  nfqwsHardening = {
    AmbientCapabilities = desyncCapabilities;
    CapabilityBoundingSet = desyncCapabilities;
    DevicePolicy = "closed";
    ExecPaths = ["/nix/store"];
    KeyringMode = "private";
    LockPersonality = true;
    MemoryMax = nfqwsMemoryCeiling;
    Nice = -10;
    NoExecPaths = ["/"];
    NoNewPrivileges = true;
    OOMScoreAdjust = -500;
    PrivateDevices = true;
    PrivateIPC = true;
    PrivateTmp = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    ProtectSystem = mkForce "strict";
    RemoveIPC = true;
    RestrictAddressFamilies = "AF_INET AF_INET6 AF_NETLINK";
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = ["@system-service" "~@privileged @resources"];
    TasksMax = nfqwsTasks;
    UMask = "0077";
  };

  helperHardening = {
    User = user;
    Group = group;
    StateDirectory = [
      stateDirectory
      "${stateDirectory}/networks"
      "${stateDirectory}/by-activity"
    ];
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
    PrivateTmp = true;
    PrivateUsers = true;
    ProcSubset = "pid";
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectProc = "invisible";
    ProtectSystem = "strict";
    RemoveIPC = true;
    RestrictAddressFamilies = "AF_UNIX AF_NETLINK";
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
    SystemCallArchitectures = "native";
    SystemCallErrorNumber = "EPERM";
    SystemCallFilter = ["@system-service" "~@privileged @resources"];
    UMask = "0077";
  };

  requireOwner = ''
    if [ "$(id -un)" != "${user}" ]; then
      echo "zapret state belongs to ${user}, start this through its systemd unit" >&2
      exit 1
    fi
  '';

  shellPaths = ''
    lock_file=${stateDir}/.lock
    networks_dir=${networksDir}
    current=${currentDir}
    index=${addedIndex}
    name_file=${nameFile}
    hostlists=(${escapeShellArgs hostlistNames})
  '';
}
