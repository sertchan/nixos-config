# nix/modules/core

```nix
./default.nix      # Imports every file in this folder
./boot.nix         # Latest kernel, systemd-boot counting and zstd initrd
./emulation.nix    # Opt-in QEMU binfmt for cross-arch Nix builds
./networking.nix   # nftables, NetworkManager, TCP BBR/FQ, ntpd-rs and resolved
./nix-settings.nix # Flakes, nh clean, cgroups, auto-UIDs, HTTP/3 and Cachix
./packages.nix     # Base CLI diagnostics (curl, dig, mtr, tcpdump, smartctl)
./security.nix     # Wheel-only sudo, kernel hardening, blacklist and THP sysfs
./shell.nix        # System Zsh setup
./system.nix       # userborn, oomd slices, smartd, journald and closure diet
./users.nix        # Creates users from modules.system.users
```

Every machine imports this whole folder through `default.nix`. Settings use `mkDefault` wherever a host or profile might want to override them.

## What each file does and why

- `boot.nix` tracks the latest Linux kernel, keeps 10 boot entries, locks the boot editor, sets a 2 second menu timeout at max console resolution, compresses initrd with zstd level 19 across all cores to save `/boot` space, and turns on systemd-boot counting so a broken generation automatically falls back to the last good one.
- `emulation.nix` stays off by default. Turning on `modules.system.emulation.enable` registers static QEMU binfmt handlers for the opposite Linux architecture (aarch64 on x86_64 and vice versa) and exposes `/run/binfmt` to the Nix sandbox.
- `networking.nix` enables nftables, drops incoming pings by default (headless servers re-enable ping), logs reverse-path drops without flooding logs with refused connections, turns on FQ + BBR + TCP Fast Open + Path MTU probing + kTLS and keeps TCP congestion windows warm after idle. It disables wait-online so boot never stalls on Wi-Fi, keeps systemd-resolved running across rebuilds, sets stable per-SSID Wi-Fi MACs with random scan MACs, marks container/bridge/Tailscale interfaces unmanaged in NetworkManager, syncs time with ntpd-rs over authenticated NTS, and runs systemd-resolved with DNS-over-TLS and LLMNR/mDNS off.
- `nix-settings.nix` turns off legacy channels and cleans stale channel paths, enables flakes, cgroups, auto-allocated UIDs, HTTP/3, keep-outputs, and `/nix/var/nix/builds`, adds the nix-community Cachix cache, pins this repo as `nixos-config` in the flake registry, schedules low-priority daily `nh clean` (keeping 5 generations and 3 days) plus weekly store optimise, and sets nix-daemon OOMScoreAdjust to 350 so runaway builds get killed before desktop apps.
- `packages.nix` installs core network and hardware diagnostics: dig, curl, dmidecode, lshw, man-pages, mtr, pciutils, smartmontools, sysstat, tcpdump, traceroute, and wget.
- `security.nix` restricts sudo to wheel, protects the kernel image and forces page table isolation, adds kernel hardening boot flags (randomized kstack offset, no vsyscall, no slab merging, shuffled page allocator, SysRq off, noresume), blacklists unused network protocols, filesystems, PC speaker (and Bluetooth when off), applies strict kernel, TTY, filesystem and BPF sysctls, disables coredumps, and tunes Transparent Hugepages via sysfs (always enabled, deferred defrag, shmem within size).
- `shell.nix` enables system-wide Zsh with autosuggestions and leaves compinit to Home Manager.
- `system.nix` enables Rust userborn, nix-ld, smartd, strict systemd shell checks, and systemd-oomd across root, system, and user slices (20 second pressure window). It caps journald at 500 MB, embeds the Git short rev in `system.configurationRevision`, removes speechd, command-not-found, nano, LVM, default packages, and installer tools (keeping nixos-option and nixos-version), hardens systemd's pager, clears legacy nixpkgs user configs, and sets `DO_NOT_TRACK = "1"`.
- `users.nix` creates every user listed in `modules.system.users` with Zsh as default shell, grants wheel and systemd linger only to `mainUser`, and adds the networkmanager group when NetworkManager is enabled.
