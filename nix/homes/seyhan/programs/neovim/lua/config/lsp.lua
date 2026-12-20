local servers = {
	"bashls",
	"clangd",
	"cssls",
	"html",
	"jsonls",
	"lua_ls",
	"marksman",
	"nil_ls",
	"nixd",
	"pyright",
	"rust_analyzer",
	"taplo",
	"ts_ls",
}

local attach_group = vim.api.nvim_create_augroup("UserLspAttach", { clear = true })

vim.api.nvim_create_autocmd("LspAttach", {
	group = attach_group,
	callback = function(event)
		local bufnr = event.buf
		local client = vim.lsp.get_client_by_id(event.data.client_id)
		if not client then
			return
		end

		local function map(lhs, rhs, desc)
			vim.keymap.set("n", lhs, rhs, { buffer = bufnr, desc = desc })
		end

		map("gd", vim.lsp.buf.definition, "Go to definition")
		map("gD", vim.lsp.buf.declaration, "Go to declaration")

		if client:supports_method("textDocument/inlayHint", bufnr) then
			map("<leader>th", function()
				vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = bufnr }), { bufnr = bufnr })
			end, "Toggle inlay hints")
		end

		if client:supports_method("textDocument/documentHighlight", bufnr) then
			local group_name = "UserLspDocumentHighlight" .. bufnr
			local group = vim.api.nvim_create_augroup(group_name, { clear = true })

			vim.api.nvim_create_autocmd({ "CursorHold", "CursorHoldI" }, {
				group = group,
				buffer = bufnr,
				callback = vim.lsp.buf.document_highlight,
			})

			vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
				group = group,
				buffer = bufnr,
				callback = vim.lsp.buf.clear_references,
			})

			vim.api.nvim_create_autocmd("LspDetach", {
				group = group,
				buffer = bufnr,
				callback = function(detach)
					local remaining = vim.tbl_filter(function(other)
						return other.id ~= detach.data.client_id
							and other:supports_method("textDocument/documentHighlight", bufnr)
					end, vim.lsp.get_clients({ bufnr = bufnr }))

					if #remaining == 0 then
						vim.lsp.buf.clear_references()
						pcall(vim.api.nvim_del_augroup_by_name, group_name)
					end
				end,
			})
		end
	end,
})

vim.lsp.enable(servers)
