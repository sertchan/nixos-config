# nix/modules/core

```nix
./default.nix      # imports everything in this folder
./boot.nix         # latest kernel and systemd-boot defaults
./networking.nix   # nftables, networkmanager, tcp bbr/fq tuning, ntpd-rs over nts, resolved
./nix-settings.nix # flakes, gc, store optimise, cachix and nh flake path
./packages.nix     # base system cli tools (curl, dig, mtr, tcpdump, smartmontools, etc)
./security.nix     # sudo wheel-only, kernel hardening sysctls and disabled coredumps
./shell.nix        # system zsh setup
./system.nix       # disables extra nixos docs and caps journald at 500m
./users.nix        # creates the main user with wheel and networkmanager groups
```

imported as a directory by every host through `default.nix`
