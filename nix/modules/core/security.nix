{
  config,
  lib,
  ...
}: let
  inherit (lib.lists) optionals;
  inherit (lib.modules) mkDefault;

  bluetoothEnabled = config.modules.system.bluetooth.enable or false;

  unusedNetworkProtocols = [
    "appletalk"
    "atm"
    "ax25"
    "dccp"
    "decnet"
    "econet"
    "netrom"
    "rds"
    "rose"
    "sctp"
    "tipc"
    "x25"
  ];

  unusedFilesystems = [
    "adfs"
    "affs"
    "bfs"
    "befs"
    "cramfs"
    "efs"
    "erofs"
    "exofs"
    "freevxfs"
    "f2fs"
    "hfs"
    "hfsplus"
    "hpfs"
    "jffs2"
    "jfs"
    "ksmbd"
    "minix"
    "nilfs2"
    "omfs"
    "qnx4"
    "qnx6"
    "sysv"
    "udf"
  ];
in {
  security = {
    sudo.execWheelOnly = true;
    protectKernelImage = mkDefault true;
    forcePageTableIsolation = mkDefault true;
  };

  boot = {
    kernelParams = [
      "randomize_kstack_offset=on"
      "vsyscall=none"
      "slab_nomerge"
      "page_alloc.shuffle=1"
      "sysrq_always_enabled=0"
      "noresume"
    ];

    blacklistedKernelModules =
      unusedNetworkProtocols
      ++ unusedFilesystems
      ++ [
        "pcspkr"
        "snd_pcsp"
      ]
      ++ optionals (!bluetoothEnabled) [
        "bluetooth"
        "btusb"
      ];

    kernel = {
      sysctl = {
        "dev.tty.ldisc_autoload" = 0;
        "dev.tty.legacy_tiocsti" = 0;
        "fs.protected_fifos" = 2;
        "fs.protected_hardlinks" = 1;
        "fs.protected_regular" = 2;
        "fs.protected_symlinks" = 1;
        "fs.suid_dumpable" = 0;
        "kernel.dmesg_restrict" = 1;
        "kernel.kexec_load_disabled" = 1;
        "kernel.kptr_restrict" = 2;
        "kernel.unprivileged_bpf_disabled" = 1;
        "net.core.bpf_jit_harden" = 2;
      };

      sysfs.kernel.mm.transparent_hugepage = {
        enabled = mkDefault "always";
        defrag = mkDefault "defer";
        shmem_enabled = mkDefault "within_size";
      };
    };
  };

  systemd = {
    coredump.settings.Coredump = {
      Storage = "none";
      ProcessSizeMax = 0;
    };

    tmpfiles.settings."coredump-privacy"."/var/lib/systemd/coredump/*".R = {};
  };
}
