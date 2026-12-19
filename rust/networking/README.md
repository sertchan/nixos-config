# rust/networking

```nix
./pihole             # unbound cache dump/load, gravity refresh and list sync over tcp
./reality-proxy      # key generator and one-shot lan qr profile server
./traffic-shaping.rs # applies the tc tbf + fq qdisc rules
./zapret             # networkmanager hook, per-network folder picker and old entry cleanup
```

called by the units under `nix/modules/services/networking`
