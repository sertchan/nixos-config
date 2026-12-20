# nix/modules/core

```nix
./default.nix      # imports everything in this folder
./boot.nix         # latest kernel and systemd-boot defaults
./networking.nix   # nftables, networkmanager, tcp bbr/fq tuning, ntpd-rs over nts, resolved
./nix-settings.nix # flakes, local registry, nh clean, keep-outputs, cachix and optional token include
./packages.nix     # base system cli tools (curl, dig, mtr, tcpdump, smartmontools, etc)
./security.nix     # sudo wheel-only, kernel hardening sysctls and disabled coredumps
./shell.nix        # system zsh setup
./system.nix       # nix-ld defaults, disabled extra nixos docs and journald 500m cap
./users.nix        # creates the main user with wheel and networkmanager groups
```

imported as a directory by every host through `default.nix`
