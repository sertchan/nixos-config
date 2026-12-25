# nix/systems/arda-nirvana

```nix
./default.nix # Services, profiles, users and timezone for this laptop
./system.nix  # Disks, LUKS, kernel modules, display outputs and fwupd
./tlp.nix     # AC vs battery CPU, GPU, Wi-Fi and disk power limits
```

Everything tied to this single laptop stays here so modules under `nix/modules/` stay machine-independent.

## What each file sets

- `default.nix` sets the Europe/Istanbul timezone, declares hardware facts (Bluetooth, sound, wireless `wlp0s20f3`, wired `enp6s0`), turns on `profiles.isp.turkTelekom`, and enables Stella, Wireshark, signed-upgrade, Pi-hole (with local Stella adblock lists), traffic shaping (19 Mbit sustained and 36 Mbit peak upload, 92 Mbit download), and reality-proxy (with per-device forwards for Pi-hole and restricted T3 Code, router page and Valetudo on the robot vacuum, and IPv4-only client traffic). It sets mainUser to seyhan with audio and Bluetooth enabled.
- `system.nix` mounts `/dev/mapper/cryptroot` (ext4 with noatime, lazytime, commit=30, and LUKS discards + bypassWorkqueues), mounts `/boot` (NIXBOOT with 0077 permissions), puts `/tmp` on tmpfs with huge pages, disables the built-in laptop panel eDP-1 in favor of the external HDMI-A-1 monitor at 75 Hz, keeps the lid closed without suspending, caps Nix max-jobs to 4, enables fwupd pointed at the boot partition, and turns on Intel microcode updates.
- `tlp.nix` runs full performance on AC power (performance governor, boost on, max Intel GPU 1300 MHz, Wi-Fi power save off, USB autosuspend off) and scales back on battery (powersave governor, boost off, max CPU 80 percent, GPU 900 MHz, Wi-Fi and audio power save on). It also selects the kyber disk scheduler, turns off the NMI watchdog, and enables HWP dynamic boost via tmpfiles.
