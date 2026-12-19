# nix/hosts

```nix
./default.nix  # machine list, only place that pulls from nix/modules
./arda-nirvana # my laptop: hardware scan, power limits and enabled services
```

to add another box, make a folder here with its hardware facts and list the layers it needs in `default.nix`
