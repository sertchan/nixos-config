{
  security.sudo.execWheelOnly = true;

  boot.kernel.sysctl = {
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

  systemd = {
    coredump.settings.Coredump = {
      Storage = "none";
      ProcessSizeMax = 0;
    };

    tmpfiles.settings."coredump-privacy"."/var/lib/systemd/coredump/*".R = {};
  };
}
