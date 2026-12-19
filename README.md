<h1 align="left">Seyhan's NixOS Configuration</h1>

<ul align="left">
  <li><a href="#introduction">Introduction</a></li>
  <li><a href="#screenshots">Screenshots</a></li>
  <li><a href="#devices">Devices</a></li>
  <li><a href="#repository-structure">Repository structure</a></li>
</ul>

## Introduction

[nix]: https://nix.dev/manual/nix/stable/
[nixos]: https://nixos.org/manual/nixos/stable/
[nixpkgs]: https://nixos.org/manual/nixpkgs/stable/
[home-manager]: https://nix-community.github.io/home-manager/

This configuration built for `arda-nirvana`, my laptop that I found lying around the house. At the moment it’s where I develop my NixOS configuration

Home Manager runs as a NixOS module, so system and my user environment come out of one evaluation and share a single nixpkgs. Everything here is built for the hardware that I actually have. I will expand this configuration when I install it to other devices that I get in the future

<!-- deno-fmt-ignore-start -->

> [!CAUTION]
> This is one device's configuration at the moment, and not a turnkey distro installer. Hardware facts,
> disk layout, timezone and `modules.system.mainUser` live under `nix/hosts/arda-nirvana/`.
> Do not point an installer at it and expect a bootable system. You can adopt it for your device, though
>
> Installation is left to the manuals on purpose. The [Nix][nix], [NixOS][nixos],
> [Nixpkgs][nixpkgs] and [Home Manager][home-manager] manuals already do that job

<!-- deno-fmt-ignore-end -->

## Screenshots

<img width="1920" height="1080" src="https://github.com/user-attachments/assets/881d0420-88a9-4fb1-a347-ac2c82be15de" />
<img width="1920" height="1080" src="https://github.com/user-attachments/assets/fd46ece0-e78c-4297-affc-e0e3dfe8da2a" />
<img width="1920" height="1080" src="https://github.com/user-attachments/assets/e3ddaa14-5b77-4521-b5e6-6853580f7a66" />

## Devices

| Host           | Platform     | Type   | CPU                                       | Root                            | ESP                      | Interfaces                           |
| -------------- | ------------ | ------ | ----------------------------------------- | ------------------------------- | ------------------------ | ------------------------------------ |
| `arda-nirvana` | x86_64-linux | laptop | 11th Gen Intel Core i7-1165G7, Tiger Lake | NVMe, LUKS `cryptroot` + ext4   | vfat, labelled `NIXBOOT` | `wlp0s20f3` wireless, `enp6s0` wired |

## Repository structure

| Path | Role |
| --- | --- |
| [`flake.nix`](flake.nix) | Declares inputs and delegates to [`nix/`](nix) |
| [`nix/flake/`](nix/flake) | Checks, formatter, Rust builder, dev shell and git hooks |
| [`nix/hosts/`](nix/hosts) | Machine registry and host facts (`arda-nirvana`) |
| [`nix/modules/`](nix/modules) | NixOS modules ([index](nix/modules/README.md)) |
| [`nix/homes/`](nix/homes) | Home Manager trees per user ([index](nix/homes/seyhan/README.md)) |
| [`rust/`](rust) | Edition 2024 Rust helpers and repo tools (`lib`, `desktop`, `networking`, `signed-upgrade`, `stella`, `repo`) |

## License

[AGPL-3.0](LICENSE)
