{modulesPath, ...}: {
  imports = [
    (modulesPath + "/installer/cd-dvd/installation-cd-minimal-new-kernel-no-zfs.nix")
    ./boot.nix
    ./image.nix
    ./nix.nix
    ./system.nix
  ];
}
