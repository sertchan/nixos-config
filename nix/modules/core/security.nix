{
  security.sudo.execWheelOnly = true;

  boot.kernel.sysctl = {
    "fs.suid_dumpable" = 0;
    "kernel.kexec_load_disabled" = 1;
    "kernel.kptr_restrict" = 2;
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
