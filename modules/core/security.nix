{
  security.sudo.execWheelOnly = true;

  boot.kernel.sysctl = {
    "kernel.kexec_load_disabled" = 1;
    "kernel.kptr_restrict" = 2;
    "net.core.bpf_jit_harden" = 2;
  };
}
