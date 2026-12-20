# rust/networking/reality-proxy

```nix
./keys.rs         # generates reality keypair, short id and per-client uuids on first start
./reality-link.rs # one-shot lan http + qr code server for importing client profiles
./harness.rs      # build-time sing-box config and forward policy verifier
```

used by `nix/modules/services/networking/reality-proxy`
