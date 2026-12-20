# nix/modules/core

```nix
./default.nix      # imports everything in this folder
./boot.nix         # latest kernel and systemd-boot defaults
./networking.nix   # nftables, networkmanager, tcp bbr/fq tuning, ntpd-rs over nts, resolved
./nix-settings.nix # flakes, local registry, nh clean, cgroups, auto-allocate-uids, http3, build-dir and cachix
./packages.nix     # base system cli tools (curl, dig, mtr, tcpdump, smartmontools, etc)
./security.nix     # sudo wheel-only, kernel hardening sysctls and disabled coredumps
./shell.nix        # system zsh setup
./system.nix       # userborn, nix-ld, strict systemd shell checks, git revision, no speechd and journald cap
./users.nix        # creates normal users from modules.system.users with wheel on mainUser
```

imported as a directory by every host through `default.nix`
