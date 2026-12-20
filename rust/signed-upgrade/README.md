# rust/signed-upgrade

```nix
./upgrade.rs # GPG-verified fetch, build, timed switch, health checks and auto rollback
./harness.rs # 13-scenario integration test suite with fake system tool shims
```

Wired by `nix/modules/services/signed-upgrade`.

## What `upgrade.rs` and `harness.rs` cover?

- `upgrade.rs` refuses unsigned commits, commits signed by any key other than the pinned fingerprint, and force-pushed history that does not descend from the last deployed commit.
- Before switching, it snapshots failed systemd units, runs `nixos-rebuild switch` under a timeout, then checks both live DNS resolution (via dig) and newly failed systemd units (via systemctl). Any failure rolls back to the previous `/run/current-system` profile automatically.
- `harness.rs` runs all 13 scenarios inside `nix flake check` using real temporary Git repos and GPG keys plus fake shims for nixos-rebuild, nix-env, dig, systemctl, and switch-to-configuration (covering hung switches, dead DNS, and newly failed systemd units).
