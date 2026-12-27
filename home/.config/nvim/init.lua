-- ============================================================================
-- init.lua — Neovim 0.12+ (native vim.pack, vim.lsp.config/enable)
-- ============================================================================
-- Append the Arch system-wide tree-sitter path
vim.opt.runtimepath:append("/usr/lib/tree-sitter")

-- Leader must be set before anything defines <leader> mappings
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Disable netrw (nvim-tree replaces it)
vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

-- We define the vim-tmux-navigator keymaps ourselves (see KEYMAPS)
vim.g.tmux_navigator_no_mappings = 1

local augroup = vim.api.nvim_create_augroup("UserConfig", { clear = true })

-- ============================================================================
-- PLUGINS (vim.pack)
-- ============================================================================

-- vim.pack has no `build` key: run post-install/update hooks via PackChanged.
-- Must be registered BEFORE vim.pack.add().
vim.api.nvim_create_autocmd("PackChanged", {
	group = augroup,
	callback = function(ev)
		local data = ev.data
		if data.spec.name == "nvim-treesitter" and (data.kind == "install" or data.kind == "update") then
			if not data.active then
				vim.cmd.packadd("nvim-treesitter")
			end
			pcall(vim.cmd, "TSUpdate")
		end
	end,
})

vim.pack.add({
	"https://github.com/echasnovski/mini.nvim",
	"https://github.com/nvim-lualine/lualine.nvim",
	"https://github.com/ibhagwan/fzf-lua",
	"https://github.com/nvim-tree/nvim-tree.lua",
	{ src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
	"https://github.com/JoosepAlviste/nvim-ts-context-commentstring",
	-- Language servers / linting / formatting
	"https://github.com/neovim/nvim-lspconfig",
	"https://github.com/mason-org/mason.nvim",
	"https://github.com/creativenull/efmls-configs-nvim",
	{
		-- Pinned to blink.cmp v1 (stable, prebuilt binaries). Revisit when
		-- migrating to v2.
		src = "https://github.com/saghen/blink.cmp",
		version = vim.version.range("1.*"),
	},
	"https://github.com/obsidian-nvim/obsidian.nvim",
	"https://github.com/mrcjkb/rustaceanvim",
	"https://github.com/christoomey/vim-tmux-navigator",
	-- Debugging
	"https://github.com/mfussenegger/nvim-dap",
	{ src = "https://github.com/igorlfs/nvim-dap-view", version = vim.version.range("1.*") },
})

vim.api.nvim_create_user_command("PackUpdate", function()
	vim.pack.update()
end, { desc = "Update plugins (vim.pack)" })

-- ============================================================================
-- OPTIONS
-- ============================================================================
vim.o.termguicolors = true
vim.o.winborder = "rounded" -- border for all floating windows (hover, diagnostics, ...)

vim.o.number = true
vim.o.cursorline = true
vim.o.wrap = false
vim.o.scrolloff = 10
vim.o.sidescrolloff = 10

vim.o.tabstop = 2
vim.o.shiftwidth = 2
vim.o.softtabstop = 2
vim.o.expandtab = true

vim.o.ignorecase = true
vim.o.smartcase = true

vim.o.signcolumn = "yes"
vim.o.colorcolumn = "100"
vim.o.showmatch = true
vim.o.completeopt = "menuone,noinsert,noselect"
vim.o.showmode = false -- mode is shown in the statusline
vim.o.pumheight = 10
vim.o.pumblend = 10
vim.o.conceallevel = 2 -- required by obsidian.nvim
vim.o.synmaxcol = 300
vim.opt.fillchars = { eob = " " } -- hide "~" on empty lines

vim.o.backup = false
vim.o.writebackup = false
vim.o.swapfile = false
vim.o.undofile = true -- undodir defaults to stdpath("state")/undo
vim.o.updatetime = 300
vim.o.timeoutlen = 500

vim.o.autowrite = false
vim.o.mouse = "a"
vim.opt.iskeyword:append("-") -- treat foo-bar as one word
vim.opt.path:append("**") -- :find into subdirectories

-- Defer clipboard provider lookup so it doesn't slow down startup
vim.schedule(function()
	vim.o.clipboard = "unnamedplus"
end)

vim.o.guicursor = "n-v-c:block,i-ci-ve:block,r-cr:hor20,o:hor50,"
	.. "a:blinkwait700-blinkoff400-blinkon250-Cursor/lCursor,sm:block-blinkwait175-blinkoff150-blinkon175"

-- Treesitter folding (falls back to no folds if a parser is missing)
vim.o.foldmethod = "expr"
vim.o.foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.o.foldlevel = 99

vim.o.splitbelow = true
vim.o.splitright = true

vim.o.wildmode = "longest:full,full"
vim.opt.diffopt:append("linematch:60")
vim.o.redrawtime = 10000
vim.o.maxmempattern = 20000

-- ============================================================================
-- COLORSCHEME + TRANSPARENCY
-- ============================================================================
local transparent_groups = {
	"Normal",
	"NormalNC",
	"EndOfBuffer",
	"NormalFloat",
	"FloatBorder",
	"SignColumn",
	"StatusLine",
	"StatusLineNC",
	"TabLine",
	"TabLineFill",
	"TabLineSel",
	-- nvim-tree
	"NvimTreeNormal",
	"NvimTreeNormalNC",
	"NvimTreeSignColumn",
	"NvimTreeEndOfBuffer",
}

-- Re-applied on every :colorscheme, otherwise the theme wipes these overrides
vim.api.nvim_create_autocmd("ColorScheme", {
	group = augroup,
	callback = function()
		for _, g in ipairs(transparent_groups) do
			vim.api.nvim_set_hl(0, g, { bg = "none" })
		end
		vim.api.nvim_set_hl(0, "TabLineFill", { bg = "none", fg = "#767676" })
		vim.api.nvim_set_hl(0, "NvimTreeWinSeparator", { fg = "#2a2a2a", bg = "none" })
		vim.api.nvim_set_hl(0, "FloatingTermNormal", { bg = "none" })
		vim.api.nvim_set_hl(0, "FloatingTermBorder", { bg = "none" })
		pcall(dofile, vim.fn.expand("~/.cache/theme/nvim.lua")) -- wallpaper colours
	end,
})
-- scripts/theme sends SIGUSR1 after a wallpaper change
vim.api.nvim_create_autocmd("Signal", {
	group = augroup,
	pattern = "SIGUSR1",
	callback = function()
		vim.cmd.colorscheme(vim.g.colors_name or "slate")
		vim.cmd.redraw()
	end,
})

vim.o.background = "dark" -- "light" for the light variant
vim.cmd.colorscheme("slate")

-- ============================================================================
-- KEYMAPS
-- ============================================================================
local map = vim.keymap.set

-- wrap-aware movement
map({ "n", "x" }, "j", function()
	return vim.v.count == 0 and "gj" or "j"
end, { expr = true, silent = true, desc = "Down (wrap-aware)" })
map({ "n", "x" }, "k", function()
	return vim.v.count == 0 and "gk" or "k"
end, { expr = true, silent = true, desc = "Up (wrap-aware)" })

map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlights" })

map("n", "n", "nzzzv", { desc = "Next search result (centered)" })
map("n", "N", "Nzzzv", { desc = "Previous search result (centered)" })
map("n", "<C-d>", "<C-d>zz", { desc = "Half page down (centered)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Half page up (centered)" })

map("x", "<leader>p", '"_dP', { desc = "Paste without yanking" })
map({ "n", "x" }, "<leader>x", '"_d', { desc = "Delete without yanking" })

map("n", "<leader>bn", "<cmd>bnext<CR>", { desc = "Next buffer" })
map("n", "<leader>bp", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<leader>bd", function()
	require("mini.bufremove").delete()
end, { desc = "Delete buffer (keep window)" })

-- vim-tmux-navigator (works as plain window navigation outside tmux)
map("n", "<C-h>", "<cmd>TmuxNavigateLeft<CR>", { desc = "Move to left window/pane" })
map("n", "<C-j>", "<cmd>TmuxNavigateDown<CR>", { desc = "Move to bottom window/pane" })
map("n", "<C-k>", "<cmd>TmuxNavigateUp<CR>", { desc = "Move to top window/pane" })
map("n", "<C-l>", "<cmd>TmuxNavigateRight<CR>", { desc = "Move to right window/pane" })

map("n", "<leader>sv", "<cmd>vsplit<CR>", { desc = "Split window vertically" })
map("n", "<leader>sh", "<cmd>split<CR>", { desc = "Split window horizontally" })
map("n", "<C-Up>", "<cmd>resize +2<CR>", { desc = "Increase window height" })
map("n", "<C-Down>", "<cmd>resize -2<CR>", { desc = "Decrease window height" })
map("n", "<C-Left>", "<cmd>vertical resize -2<CR>", { desc = "Decrease window width" })
map("n", "<C-Right>", "<cmd>vertical resize +2<CR>", { desc = "Increase window width" })

-- (Alt+h/j/k/l move lines/selections — provided by mini.move below)

map("x", "<", "<gv", { desc = "Indent left and reselect" })
map("x", ">", ">gv", { desc = "Indent right and reselect" })

map("n", "J", "mzJ`z", { desc = "Join lines and keep cursor position" })

map("n", "<leader>pa", function()
	local path = vim.fn.expand("%:p")
	vim.fn.setreg("+", path)
	vim.notify("Copied: " .. path)
end, { desc = "Copy full file path" })

local virtual_text_enabled = true
map("n", "<leader>uv", function()
	virtual_text_enabled = not virtual_text_enabled
	vim.diagnostic.config({
		virtual_text = virtual_text_enabled and { prefix = "●", spacing = 4 } or false,
	})
	vim.notify("Virtual text: " .. (virtual_text_enabled and "ON" or "OFF"))
end, { desc = "Toggle diagnostic virtual text" })

map("n", "<leader>ud", function()
	vim.diagnostic.enable(not vim.diagnostic.is_enabled())
end, { desc = "Toggle all diagnostics" })

-- ============================================================================
-- AUTOCMDS
-- ============================================================================

-- Format with efm (only when it is attached to the buffer)
local function format_with_efm(bufnr)
	for _, c in ipairs(vim.lsp.get_clients({ bufnr = bufnr, name = "efm" })) do
		if c:supports_method("textDocument/formatting", bufnr) then
			vim.lsp.buf.format({
				bufnr = bufnr,
				timeout_ms = 2000,
				filter = function(client)
					return client.name == "efm"
				end,
			})
			return
		end
	end
end

vim.api.nvim_create_autocmd("BufWritePre", {
	group = augroup,
	desc = "Format on save (efm)",
	pattern = {
		"*.lua",
		"*.py",
		"*.go",
		"*.js",
		"*.jsx",
		"*.ts",
		"*.tsx",
		"*.json",
		"*.css",
		"*.scss",
		"*.html",
		"*.sh",
		"*.bash",
		"*.zsh",
		"*.c",
		"*.cpp",
		"*.h",
		"*.hpp",
	},
	callback = function(args)
		-- skip non-file buffers (avoids weird write prompts)
		if vim.bo[args.buf].buftype ~= "" or not vim.bo[args.buf].modifiable then
			return
		end
		if vim.api.nvim_buf_get_name(args.buf) == "" then
			return
		end
		pcall(format_with_efm, args.buf)
	end,
})

vim.api.nvim_create_autocmd("TextYankPost", {
	group = augroup,
	desc = "Highlight yanked text",
	callback = function()
		vim.hl.on_yank()
	end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
	group = augroup,
	desc = "Restore last cursor position",
	callback = function(args)
		if vim.o.diff then
			return
		end
		local mark = vim.api.nvim_buf_get_mark(args.buf, '"')
		if mark[1] >= 1 and mark[1] <= vim.api.nvim_buf_line_count(args.buf) then
			pcall(vim.api.nvim_win_set_cursor, 0, mark)
		end
	end,
})

vim.api.nvim_create_autocmd("FileType", {
	group = augroup,
	desc = "Wrap, linebreak and spellcheck for prose",
	pattern = { "markdown", "text", "gitcommit" },
	callback = function()
		vim.opt_local.wrap = true
		vim.opt_local.linebreak = true
		vim.opt_local.spell = true
	end,
})

-- ============================================================================
-- PLUGIN CONFIGS
-- ============================================================================

-- mini.icons first: other plugins pick up icons through the devicons shim
require("mini.icons").setup({})
require("mini.icons").mock_nvim_web_devicons()

-- ---- Treesitter (main branch) ----------------------------------------------
do
	local ts = require("nvim-treesitter")
	ts.setup({})

	local ensure_installed = {
		"vim",
		"vimdoc",
		"rust",
		"c",
		"cpp",
		"c_sharp",
		"go",
		"html",
		"css",
		"javascript",
		"json",
		"lua",
		"markdown",
		"markdown_inline", -- needed for markdown / obsidian highlighting
		"python",
		"typescript",
		"vue",
		"svelte",
		"bash",
	}

	local installed = ts.get_installed("parsers")
	local missing = vim.tbl_filter(function(p)
		return not vim.list_contains(installed, p)
	end, ensure_installed)

	if #missing > 0 then
		if vim.fn.executable("tree-sitter") == 1 then
			ts.install(missing) -- async
		else
			vim.notify("nvim-treesitter: install the `tree-sitter` CLI to build parsers", vim.log.levels.WARN)
		end
	end

	vim.api.nvim_create_autocmd("FileType", {
		group = augroup,
		desc = "Start treesitter highlighting when a parser exists",
		callback = function(args)
			pcall(vim.treesitter.start, args.buf)
		end,
	})
end

require("ts_context_commentstring").setup({ enable_autocmd = false })

-- ---- Obsidian --------------------------------------------------------------
local function get_notes_path()
	if vim.env.NOTES_DIR and vim.env.NOTES_DIR ~= "" then
		return vim.fn.expand(vim.env.NOTES_DIR)
	end
	if vim.fn.has("wsl") == 1 then
		return "/mnt/c/Users/Rad/Documents/Notes"
	end
	return vim.fn.expand("~/Documents/Notes")
end

do
	local notes_path = get_notes_path()
	if vim.fn.isdirectory(notes_path) == 1 then
		require("obsidian").setup({
			legacy_commands = false,
			workspaces = { { name = "Notes", path = notes_path } },
			picker = { name = "fzf-lua" },
		})

		map("n", "<leader>nn", function()
			vim.cmd("Obsidian workspace Notes")
			vim.cmd("Obsidian new")
		end, { desc = "New note" })
		map("n", "<leader>nf", "<cmd>Obsidian quick_switch<CR>", { desc = "Find note" })
		map("n", "<leader>ns", "<cmd>Obsidian search<CR>", { desc = "Search notes" })
		map("n", "<leader>nt", "<cmd>Obsidian today<CR>", { desc = "Today's daily note" })
		map("n", "<leader>nw", "<cmd>Obsidian workspace<CR>", { desc = "Switch workspace" })
	end
end

-- ---- File explorer ---------------------------------------------------------
require("nvim-tree").setup({
	view = { width = 35 },
	filters = { dotfiles = false },
	renderer = { group_empty = true },
})
map("n", "<leader>e", function()
	require("nvim-tree.api").tree.toggle()
end, { desc = "Toggle file tree" })

-- ---- fzf-lua ---------------------------------------------------------------
local fzf = require("fzf-lua")
fzf.setup({})
-- vim.ui.select (code actions, etc.) goes through fzf; the run menu (F7) opens at the bottom
fzf.register_ui_select(function(ui_opts)
	if ui_opts.kind == "devtools" then
		return { winopts = { height = 0.35, width = 1, row = 1, col = 0 } }
	end
	return {}
end)

map("n", "<leader>ff", fzf.files, { desc = "Find files" })
map("n", "<leader>fg", fzf.live_grep, { desc = "Live grep" })
map("n", "<leader>fb", fzf.buffers, { desc = "Buffers" })
map("n", "<leader>fh", fzf.help_tags, { desc = "Help tags" })
map("n", "<leader>fx", fzf.diagnostics_document, { desc = "Diagnostics (document)" })
map("n", "<leader>fX", fzf.diagnostics_workspace, { desc = "Diagnostics (workspace)" })

-- ---- mini.nvim modules -----------------------------------------------------
require("mini.ai").setup({})
require("mini.comment").setup({
	options = {
		custom_commentstring = function()
			return require("ts_context_commentstring.internal").calculate_commentstring() or vim.bo.commentstring
		end,
	},
})
require("mini.move").setup({}) -- Alt+h/j/k/l
require("mini.surround").setup({})
require("mini.cursorword").setup({})
require("mini.indentscope").setup({})
require("mini.pairs").setup({})
require("mini.trailspace").setup({})
require("mini.bufremove").setup({})
require("mini.notify").setup({})
vim.notify = require("mini.notify").make_notify() -- route vim.notify through mini.notify
require("mini.sessions").setup({}) -- :lua MiniSessions.write("name") / .read("name")
require("mini.git").setup({})
require("mini.diff").setup({
	view = {
		style = "sign",
		signs = { add = "▎", change = "▎", delete = "▎" },
	},
	mappings = {
		apply = "<leader>hs", -- operator: stage hunk(s), e.g. <leader>hsih / gh object
	},
})

map("n", "<leader>hp", function()
	require("mini.diff").toggle_overlay()
end, { desc = "Preview diff overlay" })
map("n", "<leader>hb", function()
	require("mini.git").show_at_cursor()
end, { desc = "Git blame/show at cursor" })

-- Statusline
require("lualine").setup({
	options = {
		theme = "auto",
		component_separators = { left = "", right = "" },
		section_separators = { left = "", right = "" },
	},
	sections = {
		lualine_a = { "mode" },
		lualine_b = { { "branch", icon = "\u{e725}" } },
		lualine_c = { { "filename", path = 0 } },
		lualine_x = {
			function()
				local size = vim.fn.getfsize(vim.fn.expand("%"))
				if size < 0 then
					return ""
				elseif size < 1024 then
					return size .. "B"
				elseif size < 1024 * 1024 then
					return string.format("%.1fK", size / 1024)
				end
				return string.format("%.1fM", size / 1024 / 1024)
			end,
			{ "filetype", icon_only = false },
		},
		lualine_y = { "location" },
		lualine_z = { "progress" },
	},
	inactive_sections = {
		lualine_c = { { "filename", path = 0 } },
		lualine_x = { "filetype" },
	},
})

-- Show available keymaps as you type a prefix
local miniclue = require("mini.clue")
miniclue.setup({
	triggers = {
		{ mode = { "n", "x" }, keys = "<Leader>" },
		{ mode = { "n", "x" }, keys = "g" },
		{ mode = { "n", "x" }, keys = "z" },
		{ mode = { "n", "x" }, keys = "'" },
		{ mode = { "n", "x" }, keys = "`" },
		{ mode = { "n", "x" }, keys = '"' },
		{ mode = { "i", "c" }, keys = "<C-r>" },
		{ mode = "i", keys = "<C-x>" },
		{ mode = "n", keys = "[" },
		{ mode = "n", keys = "]" },
		{ mode = "n", keys = "<C-w>" },
	},
	clues = {
		miniclue.gen_clues.builtin_completion(),
		miniclue.gen_clues.g(),
		miniclue.gen_clues.marks(),
		miniclue.gen_clues.registers(),
		miniclue.gen_clues.windows(),
		miniclue.gen_clues.z(),
		{ mode = "n", keys = "<Leader>b", desc = "+Buffers" },
		{ mode = "n", keys = "<Leader>d", desc = "+Debug / diagnostics" },
		{ mode = "n", keys = "<Leader>f", desc = "+Find" },
		{ mode = "n", keys = "<Leader>g", desc = "+Goto (LSP)" },
		{ mode = "n", keys = "<Leader>h", desc = "+Git hunks" },
		{ mode = "n", keys = "<Leader>n", desc = "+Notes / diagnostics nav" },
		{ mode = "n", keys = "<Leader>s", desc = "+Splits" },
		{ mode = "n", keys = "<Leader>u", desc = "+UI toggles" },
	},
})

-- ============================================================================
-- LSP, Linting, Formatting & Completion
-- ============================================================================
require("mason").setup({})

-- Mason doesn't auto-install anything. Run :ToolsInstall once to fetch every
-- server / linter / formatter this config uses.
local mason_tools = {
	-- language servers
	"lua-language-server",
	"pyright",
	"bash-language-server",
	"typescript-language-server",
	"gopls",
	"clangd",
	"omnisharp",
	"efm",
	-- formatters / linters used through efm
	"stylua",
	"ruff",
	"prettierd",
	"eslint_d",
	"fixjson",
	"shellcheck",
	"shfmt",
	"cpplint",
	"gofumpt",
	"revive",
	-- Additional common language servers
	"rust-analyzer",
	"jdtls",
	"kotlin-language-server",
	"phpactor",
	"ruby-lsp",
	"zls",
	"elixir-ls",
	"haskell-language-server",
	"julia-lsp",
	"terraform-ls",
	"texlab",
	-- DAP adapters
	"debugpy",
	"codelldb",
	"delve",
	"js-debug-adapter",
	"netcoredbg",
	"java-debug-adapter",
	"bash-debug-adapter",
	"local-lua-debugger-vscode",
	"perl-debug-adapter",
	"php-debug-adapter",
}

vim.api.nvim_create_user_command("ToolsInstall", function()
	local registry = require("mason-registry")
	registry.refresh(function()
		for _, name in ipairs(mason_tools) do
			local ok, pkg = pcall(registry.get_package, name)
			if ok and not pkg:is_installed() then
				vim.notify("Mason: installing " .. name)
				pkg:install()
			end
		end
	end)
end, { desc = "Install LSP servers, formatters, linters and DAP adapters via Mason" })

local sev = vim.diagnostic.severity
vim.diagnostic.config({
	virtual_text = false,
	signs = {
		text = {
			[sev.ERROR] = "\u{f057} ",
			[sev.WARN] = "\u{f071} ",
			[sev.INFO] = "\u{f05a}",
			[sev.HINT] = "\u{ea61}",
		},
	},
	underline = true,
	update_in_insert = false,
	severity_sort = true,
	float = { source = true, header = "", prefix = "", focusable = false, style = "minimal" },
})

vim.api.nvim_create_autocmd("LspAttach", {
	group = augroup,
	callback = function(ev)
		local client = vim.lsp.get_client_by_id(ev.data.client_id)
		if not client then
			return
		end
		local bufnr = ev.buf
		local function bmap(lhs, rhs, desc)
			map("n", lhs, rhs, { silent = true, buffer = bufnr, desc = desc })
		end

		bmap("<leader>gd", function()
			fzf.lsp_definitions({ jump1 = true })
		end, "Go to definition (fzf)")
		bmap("<leader>gD", vim.lsp.buf.definition, "Go to definition")
		bmap("<leader>gS", function()
			vim.cmd("vsplit")
			vim.lsp.buf.definition()
		end, "Definition in vertical split")

		bmap("<leader>ca", vim.lsp.buf.code_action, "Code action")
		bmap("<leader>rn", vim.lsp.buf.rename, "Rename symbol")

		bmap("<leader>D", function()
			vim.diagnostic.open_float({ scope = "line" })
		end, "Line diagnostics")
		bmap("<leader>d", function()
			vim.diagnostic.open_float({ scope = "cursor" })
		end, "Cursor diagnostics")
		bmap("<leader>nd", function()
			vim.diagnostic.jump({ count = 1 })
		end, "Next diagnostic")
		bmap("<leader>pd", function()
			vim.diagnostic.jump({ count = -1 })
		end, "Previous diagnostic")

		-- K (hover) is a built-in LSP default in Neovim 0.10+

		bmap("<leader>fr", fzf.lsp_references, "References")
		bmap("<leader>ft", fzf.lsp_typedefs, "Type definitions")
		bmap("<leader>fs", fzf.lsp_document_symbols, "Document symbols")
		bmap("<leader>fw", fzf.lsp_workspace_symbols, "Workspace symbols")
		bmap("<leader>fi", fzf.lsp_implementations, "Implementations")

		if client:supports_method("textDocument/codeAction", bufnr) then
			bmap("<leader>oi", function()
				vim.lsp.buf.code_action({
					context = { only = { "source.organizeImports" }, diagnostics = {} },
					apply = true,
				})
				vim.defer_fn(function()
					if vim.api.nvim_buf_is_valid(bufnr) then
						format_with_efm(bufnr)
					end
				end, 50)
			end, "Organize imports + format")
		end
	end,
})

map("n", "<leader>q", function()
	vim.diagnostic.setloclist({ open = true })
end, { desc = "Diagnostics to location list" })
require("blink.cmp").setup({
	keymap = {
		preset = "none",
		["<C-Space>"] = { "show", "hide" },
		["<CR>"] = { "accept", "fallback" },
		["<C-j>"] = { "select_next", "fallback" },
		["<C-k>"] = { "select_prev", "fallback" },
		["<Tab>"] = { "snippet_forward", "fallback" },
		["<S-Tab>"] = { "snippet_backward", "fallback" },
	},

	appearance = {
		nerd_font_variant = "mono",
	},

	completion = {
		menu = {
			auto_show = true,
		},
	},

	signature = {
		enabled = true,
	},

	sources = {
		default = { "lsp", "path", "snippets", "buffer" },

		providers = {
			lsp = {
				async = true,
				timeout_ms = 500,
				fallbacks = { "buffer" },
			},
		},
	},

	fuzzy = {
		implementation = "prefer_rust",
		prebuilt_binaries = {
			download = true,
		},
	},
})

vim.g.rustaceanvim = { server = { capabilities = capabilities } }

do
	local stylua = require("efmls-configs.formatters.stylua")
	local ruff_lint = require("efmls-configs.linters.ruff")
	local ruff_format = require("efmls-configs.formatters.ruff")
	local prettier_d = require("efmls-configs.formatters.prettier_d")
	local eslint_d = require("efmls-configs.linters.eslint_d")
	local fixjson = require("efmls-configs.formatters.fixjson")
	local shellcheck = require("efmls-configs.linters.shellcheck")
	local shfmt = require("efmls-configs.formatters.shfmt")
	local cpplint = require("efmls-configs.linters.cpplint")
	local clangfmt = require("efmls-configs.formatters.clang_format")
	local go_revive = require("efmls-configs.linters.go_revive")
	local gofumpt = require("efmls-configs.formatters.gofumpt")

	vim.lsp.config("efm", {
		filetypes = {
			"c",
			"cpp",
			"css",
			"go",
			"html",
			"javascript",
			"javascriptreact",
			"json",
			"jsonc",
			"lua",
			"markdown",
			"python",
			"sh",
			"typescript",
			"typescriptreact",
			"vue",
			"svelte",
		},
		init_options = { documentFormatting = true },
		settings = {
			languages = {
				c = { clangfmt, cpplint },
				cpp = { clangfmt, cpplint },
				go = { gofumpt, go_revive },
				css = { prettier_d },
				html = { prettier_d },
				javascript = { eslint_d, prettier_d },
				javascriptreact = { eslint_d, prettier_d },
				typescript = { eslint_d, prettier_d },
				typescriptreact = { eslint_d, prettier_d },
				vue = { eslint_d, prettier_d },
				svelte = { eslint_d, prettier_d },
				json = { fixjson },
				jsonc = { fixjson },
				lua = { stylua }, -- diagnostics come from lua_ls
				markdown = { prettier_d },
				python = { ruff_lint, ruff_format },
				sh = { shellcheck, shfmt },
			},
		},
	})
end

-- The Java debugger is a plug-in of the Java language server
vim.lsp.config("jdtls", {
	init_options = {
		bundles = vim.fn.glob(
			vim.fn.stdpath("data") .. "/mason/share/java-debug-adapter/com.microsoft.java.debug.plugin-*.jar",
			false,
			true
		),
	},
})

vim.lsp.enable({
	-- Core language servers already used by this configuration.
	"lua_ls",
	"pyright",
	"bashls",
	"ts_ls",
	"gopls",
	"clangd",
	"omnisharp",
	-- Additional common programming languages.
	-- Rust is managed by rustaceanvim below, so rust-analyzer is not enabled here.
	"jdtls",
	"kotlin_language_server",
	"phpactor",
	"ruby_lsp",
	"zls",
	"elixirls",
	"hls",
	"julials",
	"terraformls",
	"texlab",
	"efm",
})

-- ============================================================================
-- DEVELOPMENT WORKFLOW (run/debug)
-- ============================================================================
require("devtools").setup()

-- ============================================================================
-- FLOATING TERMINAL
-- ============================================================================
vim.api.nvim_create_autocmd("TermClose", {
	group = augroup,
	desc = "Close terminal buffer when the shell exits cleanly",
	callback = function(args)
		-- DevTools keeps completed run output visible in its bottom terminal.
		-- The debugger's terminal ("dap-type") stays for the same reason.
		if vim.b[args.buf].devtools_terminal or vim.b[args.buf]["dap-type"] then
			return
		end
		if vim.v.event.status == 0 then
			vim.schedule(function()
				if vim.api.nvim_buf_is_valid(args.buf) then
					vim.api.nvim_buf_delete(args.buf, { force = true })
				end
			end)
		end
	end,
})

vim.api.nvim_create_autocmd("TermOpen", {
	group = augroup,
	callback = function()
		vim.opt_local.number = false
		vim.opt_local.relativenumber = false
		vim.opt_local.signcolumn = "no"
	end,
})

local term = { buf = nil, win = nil }

local function term_is_open()
	return term.win ~= nil and vim.api.nvim_win_is_valid(term.win)
end

local function term_close()
	if term_is_open() then
		vim.api.nvim_win_close(term.win, false)
	end
	term.win = nil
end

local function floating_terminal()
	if term_is_open() then
		return term_close()
	end

	if not term.buf or not vim.api.nvim_buf_is_valid(term.buf) then
		term.buf = vim.api.nvim_create_buf(false, true)
		vim.bo[term.buf].bufhidden = "hide"
	end

	local width = math.floor(vim.o.columns * 0.8)
	local height = math.floor(vim.o.lines * 0.8)
	term.win = vim.api.nvim_open_win(term.buf, true, {
		relative = "editor",
		width = width,
		height = height,
		row = math.floor((vim.o.lines - height) / 2),
		col = math.floor((vim.o.columns - width) / 2),
		style = "minimal",
		border = "rounded",
	})
	vim.wo[term.win].winblend = 0
	vim.wo[term.win].winhighlight = "Normal:FloatingTermNormal,FloatBorder:FloatingTermBorder"

	if vim.bo[term.buf].buftype ~= "terminal" then
		vim.fn.jobstart(vim.o.shell, { term = true })
	end
	vim.cmd("startinsert")

	-- close the float (not the shell) when focus leaves it
	vim.api.nvim_create_autocmd("BufLeave", {
		group = augroup,
		buffer = term.buf,
		once = true,
		callback = term_close,
	})
end

map("n", "<leader>t", floating_terminal, { silent = true, desc = "Toggle floating terminal" })
map("t", "<Esc>", "<C-\\><C-n>", { silent = true, desc = "Terminal normal mode" })
map("t", "<C-q>", term_close, { silent = true, desc = "Close floating terminal" })
