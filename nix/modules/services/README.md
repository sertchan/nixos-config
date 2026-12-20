# nix/modules/services

```nix
./networking     # OpenSSH, Pi-hole, Reality proxy, traffic shaping, Wireshark, zapret
./secrets.nix    # Opt-in sops-nix runtime secret decryption using age
./signed-upgrade # Automatic GPG-verified system upgrades with rollback
./stella         # Host kernel/zram tuning and hardware telemetry exporters
```

Every service here stays off until a host explicitly sets `.enable = true`.

## `secrets.nix`

Wraps sops-nix under `modules.services.secrets`. When enabled, it reads the host age key from `/var/lib/sops-nix/key.txt` (configurable via `ageKeyFile`) and disables legacy SSH-key decryption. Secrets stay encrypted in Git and are decrypted only into tmpfs at boot so plaintext never enters the Nix store.
