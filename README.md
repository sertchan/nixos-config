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

This configuration is built for `arda-nirvana`, my laptop that I found lying around the house. At the moment it is where I develop my NixOS configuration.

Home Manager runs as a NixOS module, so the system and my user environment come out of one evaluation and share a single nixpkgs. Everything here is built for the hardware that I actually have. I will expand this configuration when I install it on other devices in the future.

<!-- deno-fmt-ignore-start -->

> [!CAUTION]
> This is one device's configuration at the moment, and not a turnkey distro installer. Hardware facts,
> disk layout, timezone, and `modules.system.mainUser` live under `nix/systems/arda-nirvana/`.
> Do not point an installer at it and expect a bootable system. You can adapt it for your device, though.
>
> Installation is left to the manuals on purpose. The [Nix][nix], [NixOS][nixos],
> [Nixpkgs][nixpkgs], and [Home Manager][home-manager] manuals already do that job.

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

There are no comments inside code files in this repo, so every folder carries its own `README.md` explaining what each file does and why it exists.

| Path | Role |
| --- | --- |
| [flake.nix](flake.nix) | Pins nixpkgs, home-manager and sops-nix, then hands off to [nix/](nix) |
| [nix/systems/](nix/systems) | Machine list, host hardware facts, fleet inventory and installer ISO ([index](nix/systems/README.md)) |
| [nix/homes/](nix/homes) | User environment for Niri, Neovim, Firefox, Ghostty, Git and packages ([index](nix/homes/README.md)) |
| [nix/modules/](nix/modules) | Reusable NixOS lego blocks split by area ([index](nix/modules/README.md)) |
| [nix/flake/](nix/flake) | Checks, formatter, Rust builder, dev shell, apps and git hooks ([index](nix/flake/README.md)) |
| [rust/](rust) | Zero-crate Edition 2024 Rust tools that replace shell, awk and jq helpers ([index](rust/README.md)) |

## License

[AGPL-3.0](LICENSE)
