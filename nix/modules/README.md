# modules

```nix
./core     # defaults every machine gets, imported as a directory
./desktop  # niri session and everything that needs a display attached
./hardware # pure chip drivers, imported only on machines with that hardware
./options  # shared module options read across trees (device, system, style)
./profiles # isp or role presets that combine other module options
./services # opt-in daemons and network services, gated behind .enable
```

`core` and `desktop` are imported as directories through their `default.nix` files. `hardware`, `options`, `profiles` and `services` are composed in `nix/hosts/default.nix` so each host takes only the layers and chips it needs
