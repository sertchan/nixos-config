local flake = '(builtins.getFlake "nixos-config")'
local host = flake .. ".nixosConfigurations.arda-nirvana"

return {
	cmd = { "nixd" },
	filetypes = { "nix" },
	root_markers = { "flake.nix", ".git" },
	settings = {
		nixd = {
			nixpkgs = {
				expr = "import " .. flake .. ".inputs.nixpkgs { }",
			},
			formatting = {
				command = { "alejandra" },
			},
			options = {
				nixos = {
					expr = host .. ".options",
				},
				home_manager = {
					expr = host .. ".options.home-manager.users.type.getSubOptions []",
				},
			},
		},
	},
}
