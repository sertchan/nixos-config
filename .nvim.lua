local root = vim.fn.getcwd()
local flake = string.format('(builtins.getFlake "%s")', root)
local host = string.format("%s.nixosConfigurations.arda-nirvana", flake)

vim.lsp.config("nixd", {
	settings = {
		nixd = {
			nixpkgs = {
				expr = string.format("import %s.inputs.nixpkgs { }", flake),
			},
			formatting = {
				command = { "alejandra" },
			},
			options = {
				nixos = {
					expr = string.format("%s.options", host),
				},
				home_manager = {
					expr = string.format("%s.options.home-manager.users.type.getSubOptions []", host),
				},
			},
		},
	},
})
vim.lsp.enable("nixd")
