{
  security.sudo.execWheelOnly = true;

  boot.kernel.sysctl = {
    "kernel.kptr_restrict" = 2;
    "net.core.bpf_jit_harden" = 2;
  };
}
