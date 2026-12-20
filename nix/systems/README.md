# nix/systems

```nix
./default.nix  # machine registry, only place that pulls from nix/modules
./mk-host.nix  # shared host builder (readOnlyPkgs, hostname, auto host folder)
./arda-nirvana # my laptop: hardware scan, power limits and enabled services
```

to add another box, make a folder here with its hardware facts and add a `mkHost` call in `default.nix`
