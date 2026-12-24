# nix/modules/desktop

```nix
./default.nix      # Imports every desktop module
./audio.nix        # PipeWire, WirePlumber BlueZ codecs and rtkit
./bluetooth.nix    # BlueZ, reconnect policy and mpris-proxy
./clipboard.nix    # cliphist in RAM, wl-clipboard-rs and wl-clip-persist
./file-manager.nix # gvfs and udiskie automounter
./fonts.nix        # Font packages, hinting and decompressed font dir
./niri.nix         # Niri compositor, Soteria polkit agent and tty1 autostart
./nix-ld.nix       # Desktop GUI libraries for unpatched binaries under nix-ld
```

System-side pieces for graphical machines. User dotfiles for the same apps sit under `nix/homes/seyhan/desktop`.

## What each file does and why

- `audio.nix` runs when `modules.system.audio.enable` is on (and fails evaluation if `modules.device.hasSound` is false). It disables PulseAudio, enables rtkit and PipeWire (32-bit ALSA and Pulse compatibility), turns on quantum checks, and enables WirePlumber high-quality Bluetooth audio (SBC-XQ, mSBC, LDAC HQ, and hardware volume).
- `bluetooth.nix` runs when `modules.system.bluetooth.enable` is on (asserting `modules.device.hasBluetooth`). It disables the SAP plugin, enables fast connect, multi-profile, and experimental features (for headset battery reporting), configures automatic reconnect backoff, and runs mpris-proxy so Bluetooth media buttons work.
- `clipboard.nix` keeps clipboard history in tmpfs (`$XDG_RUNTIME_DIR/cliphist/db`, mode 0700, max 100 items) so copied text never hits disk, uses Rust wl-clipboard-rs to feed cliphist, and runs wl-clip-persist with a MIME filter that skips password manager entries.
- `file-manager.nix` enables gvfs (trash, MTP, and network shares in Nautilus) and runs udiskie under the graphical session to auto-mount USB drives.
- `fonts.nix` installs Literata, Adwaita Sans/Mono, Adwaita Mono Nerd Font, Corefonts, and Noto (including Emoji and CJK), sets slight hinting with RGB subpixel rendering, and decompresses fonts in the system font directory.
- `niri.nix` enables Niri and patches `niri-session` so systemd user environment import passes explicit variable names instead of triggering systemd's full-env warning. It installs xwayland-satellite, enables Rust Soteria as the graphical Polkit prompt, starts Niri automatically after login on tty1, enables Wayland mode for Electron and Chromium apps, caps desktop systemd stop timeouts at 15 seconds, and creates `~/Pictures/Screenshots` (0700).
- `nix-ld.nix` adds Chromium and GUI runtime libraries (GLib, NSS, ATK, X11, GBM, ALSA, Cairo, Pango, CUPS) to `programs.nix-ld.libraries` so unpatched desktop tools like T3 Code's preview browser launch cleanly on NixOS.
