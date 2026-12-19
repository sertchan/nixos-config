# nix/hosts

```text
./default.nix  # device registry composing core, services, profiles, desktop and hardware
./arda-nirvana # laptop host facts (default.nix, system.nix hardware scan, tlp.nix power)
```

`default.nix` is the only file that imports from `nix/modules/`. Adding a new machine means creating a subfolder with its facts and wiring the layers it needs in `default.nix`
