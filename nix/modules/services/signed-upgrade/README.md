# nix/modules/services/signed-upgrade

```nix
./default.nix # Imports service and integration checks
./service.nix # Options, daily timer, Polkit rule and hardened unit
./checks.nix  # 13-scenario test check for verify, switch and rollback
./owner.asc   # Owner GPG public key used to verify commits before build
```

The only sanctioned way to activate a new configuration on this machine (`systemctl start signed-upgrade.service`), plus a daily timer at 04:40.

## How an upgrade runs safely

1. Fetches `origin/main` into `/var/lib/signed-upgrade/repository`.
2. Imports `owner.asc` into a fresh temporary keyring and verifies that HEAD carries a valid GPG signature from the pinned fingerprint.
3. Checks that HEAD is a direct descendant of the last deployed commit (refusing force-pushed history or rollbacks to old commits).
4. Builds the flake target before touching the running system.
5. Records current failed systemd units, then runs `nixos-rebuild switch` inside a hard timeout watchdog (300 seconds by default).
6. After switching, verifies two health gates: live DNS resolution and zero newly failed systemd units.
7. If the switch hangs, exits nonzero, breaks DNS, or causes any new systemd unit to fail, it restores the previous system profile and switches back automatically.

`service.nix` keeps restart-if-changed and stop-if-changed off so activation never kills the running upgrade, and adds a narrow Polkit rule allowing the operator to start only `signed-upgrade.service` without a password.

The Rust runner and test harness live under `rust/signed-upgrade`.
