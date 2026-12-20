# nix/modules/profiles

```nix
./cloud.nix            # VM hardware defaults (no linux-firmware, QEMU guest, virtio)
./headless.nix         # Server defaults (watchdog, no fonts/sleep/emergency/registry)
./isp/turk-telekom.nix # Turk Telekom fixes (IPv4-first, zapret, reality-proxy)
```

Profiles flip options on other modules for a specific role or network. A machine outside that setup simply leaves the profile off.

## What each profile changes?

- `cloud.nix` strips bare-metal bloat from cloud VMs: disables redistributable firmware (saving hundreds of megabytes of linux-firmware), turns off fwupd and smartd, turns on qemuGuest, and includes common virtio, NVMe, and SCSI initrd modules.
- `headless.nix` prepares a server with no monitor attached: disables fonts, XDG desktop bits, udisks2, suspend/hibernation, and systemd emergency mode (which would hang a remote box on boot failure), sets 20s/30s hardware watchdogs, panics on boot failure, allows ICMP ping, and clears `nix.registry` so servers do not carry an extra pinned nixpkgs tarball.
- `isp/turk-telekom.nix` bundles workarounds specific to Turk Telekom links. See `isp/README.md` for details.
