# nix/modules/services/signed-upgrade

```nix
./default.nix # imports service and checks
./service.nix # options, daily timer, polkit rule and hardened oneshot unit
./checks.nix  # 12-scenario integration test check for verify, switch and rollback
./owner.asc   # my gpg public key used to verify commits before building
```

the upgrade runner and test harness live under `rust/signed-upgrade`
