-- lua/devtools.lua — run and debug anything, like an IDE
--
--   F5        run: the file, or what was picked last for this project
--   F6        debug the same thing / continue to the next breakpoint
--   F7        menu: file, framework commands, make targets, own command, ...
--             (Shift+F5 does the same)
--   F4        stop; when nothing runs, close the result window
--   F9        breakpoint           Shift+F9  breakpoint with a condition
--   F10       step over
--   F8        step into (F11 is full screen in dwl)   Shift+F8  step out
--   F12       show / hide the result window
--
-- Build commands and built programs: ~/dev/runner (README.md there)
-- Parts:  devtools/langs.lua     how to run one file; devtools/defaults.lua the commands
--         devtools/libs.lua      finds the libraries and imports a file uses
--         devtools/projects.lua  what a project offers (frameworks, make, ...)
--         devtools/debug.lua     debuggers
--         devtools/panel.lua     the result window at the bottom
--         devtools/util.lua      helpers, remembered choices

local util = require("devtools.util")
local panel = require("devtools.panel")
local langs = require("devtools.langs")
local libs = require("devtools.libs")
local projects = require("devtools.projects")
local debugger = require("devtools.debug")

local M = {}

local root_markers = {
	".git",
	"Cargo.toml",
	"go.mod",
	"package.json",
	"pyproject.toml",
	"uv.lock",
	"Makefile",
	"CMakeLists.txt",
	"pom.xml",
	"build.gradle",
	"build.gradle.kts",
	".classpath", -- Eclipse
	".project",
	".settings",
}

local last_file -- { file, ft }: F5 also works from the result window or file tree
local last_run -- options of the last panel.run

-- What the keys act on
local function context()
	local buf = vim.api.nvim_get_current_buf()
	local name = vim.api.nvim_buf_get_name(buf)
	if vim.bo[buf].buftype == "" and name ~= "" then
		last_file = { file = vim.fs.normalize(vim.fn.fnamemodify(name, ":p")), ft = vim.bo[buf].filetype }
	end
	local c = {}
	if last_file then
		c.file, c.ft = last_file.file, last_file.ft
		c.dir = vim.fs.dirname(c.file)
		c.root = vim.fs.root(c.file, root_markers) or c.dir
	else
		c.dir = vim.fs.normalize(vim.fn.getcwd())
		c.root, c.ft = c.dir, ""
	end

	-- programs installed inside the project (venv, node_modules) come first
	local path = {}
	for _, bin in ipairs({ ".venv/bin", "venv/bin", "node_modules/.bin", "vendor/bin" }) do
		local found = vim.fs.find(bin, { path = c.dir, upward = true, stop = vim.env.HOME, type = "directory" })
		vim.list_extend(path, found)
	end
	c.env = { PYTHONPYCACHEPREFIX = util.state_dir .. "/pycache" } -- no __pycache__ beside the sources
	if #path > 0 then
		c.env.PATH = table.concat(path, ":") .. ":" .. vim.env.PATH
	end
	return c
end

-- Save this project's changed files, as an IDE does before it runs
local function save_files(c)
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		local name = vim.api.nvim_buf_get_name(buf)
		if
			vim.bo[buf].modified
			and vim.bo[buf].buftype == ""
			and (name == c.file or vim.startswith(name, c.root .. "/"))
		then
			vim.api.nvim_buf_call(buf, function()
				local ok, err = pcall(vim.cmd, "silent write")
				if not ok then
					util.err("Not saved: " .. tostring(err))
				end
			end)
		end
	end
end

local function run_in_panel(opts)
	debugger.hide()
	last_run = opts
	panel.run(opts)
end

-- A library the file uses is not on this computer: say which package has it
local function report_missing(c)
	for header, package in pairs(c.missing or {}) do
		util.notify(
			package ~= "" and string.format("%s is not installed. Package: %s", header, package)
				or header .. " is not in this project and not in an installed package",
			vim.log.levels.WARN
		)
	end
end

-- Python / JavaScript / Go imports that are not installed: offer to install
-- them, then go on. One Enter; "No" runs the file as it is.
local function with_imports(c, modules, go_on)
	local need = c.file and libs.missing(c, langs.python(c.dir), modules)
	if not need then
		return go_on(c)
	end
	local yes, no = "Install and run:  " .. need.label, "Run without installing"
	vim.ui.select({ yes, no }, {
		prompt = "Not installed: " .. table.concat(need.names, ", ") .. "  ",
		kind = "devtools",
	}, function(answer)
		if answer == no then
			vim.schedule(function()
				go_on(c)
			end)
		elseif answer == yes then
			vim.schedule(function()
				panel.run({
					cmd = need.cmd,
					cwd = need.cwd,
					env = c.env,
					title = need.label,
					on_exit = function(code)
						if code == 0 then
							go_on(c)
						end
					end,
				})
			end)
		end
	end)
end

-- ---- What an entry of the menu does -------------------------------------------
local function run_file_now(c)
	-- a run.sh of the runner folder is open: run just that
	if vim.startswith(c.file, util.runner .. "/programs/") and vim.fs.basename(c.file) == "run.sh" then
		return run_in_panel({ cmd = "sh " .. util.q(c.file), cwd = c.dir, env = c.env, title = c.file })
	end
	local spec, err = langs.resolve(c)
	if not spec then
		return util.notify(err, vim.log.levels.WARN)
	end
	report_missing(c)
	local args = util.get("args", c.file)
	run_in_panel({
		cmd = "sh " .. util.q(spec.script) .. (args and " " .. args or ""),
		cwd = c.root,
		env = c.env,
		title = vim.fs.basename(c.file) .. (args and " " .. args or "") .. (spec.edited and "   (your run.sh)" or ""),
	})
end

local function debug_file_now(c)
	local spec, err = langs.resolve(c)
	if not spec then
		return util.notify(err, vim.log.levels.WARN)
	end
	report_missing(c)
	local args = require("dap.utils").splitstr(util.get("args", c.file) or "")
	debugger.file(spec, args, { root = c.root, env = c.env })
end

local function run_file(c)
	with_imports(c, nil, run_file_now)
end

local function debug_file(c)
	with_imports(c, nil, debug_file_now)
end

local function run_target_now(t, c)
	if not t.cmd then -- launch.json: start it without breakpoints
		return debugger.target(t, { env = c.env, no_debug = true })
	end
	local cmd = (t.build and not t.build_only_debug) and (t.build .. " && " .. t.cmd) or t.cmd
	run_in_panel({ cmd = cmd, cwd = t.cwd, env = c.env, title = t.name:gsub("%s%s+.*", "") })
end

-- the command is made again after an install: it may use the new Python
local function fresh(t, c)
	for _, new in ipairs(t.modules and projects.find(c) or {}) do
		if new.name == t.name then
			return new
		end
	end
	return t
end

local function run_target(t, c)
	if not t.modules then
		return run_target_now(t, c)
	end
	with_imports(c, t.modules, function()
		run_target_now(fresh(t, c), c)
	end)
end

local function debug_target(t, c)
	local function go()
		debugger.target(fresh(t, c), { env = c.env })
	end
	if t.modules then
		with_imports(c, t.modules, go)
	else
		go()
	end
end

local function run_custom(command, c, root)
	local cmd = command
	if c.file then
		local vars = langs.variables(c)
		vars.root = util.q(root)
		vim.fn.mkdir(util.program_dir(c.file), "p") -- for {out}
		cmd = langs.expand(command, vars)
	end
	run_in_panel({ cmd = cmd, cwd = root, env = c.env, title = command })
end

-- Open a file in the editor, not in the result window
local function open(path)
	if vim.b.devtools_terminal then
		vim.cmd("wincmd p")
	end
	vim.cmd.edit(vim.fn.fnameescape(path))
end

local function ask_command(c, root)
	vim.ui.input({
		prompt = "Command ({file} {dir} {stem} {root} are filled in): ",
		default = util.get("command", root) or "",
		completion = "shellcmdline",
	}, function(command)
		if command and vim.trim(command) ~= "" then
			util.set("command", root, command)
			util.set("choice", root, "command")
			run_custom(command, c, root)
		end
	end)
end

local function ask_args(c)
	vim.ui.input({
		prompt = "Arguments for " .. vim.fs.basename(c.file) .. ": ",
		default = util.get("args", c.file) or "",
		completion = "file",
	}, function(args)
		if args then
			util.set("args", c.file, vim.trim(args) ~= "" and args or nil)
		end
	end)
end

-- ---- Menu -----------------------------------------------------------------------
local function menu(c, targets, root, debugging)
	local items = {}
	if c.file then
		table.insert(items, {
			label = "Current file: " .. vim.fs.basename(c.file),
			key = "file",
			go = function()
				(debugging and debug_file or run_file)(c)
			end,
		})
	end
	for _, t in ipairs(targets) do
		if not debugging or t.debug then
			table.insert(items, {
				label = t.name,
				key = not t.once and "target:" .. t.name or nil,
				go = function()
					if debugging then
						debug_target(t, c)
					else
						run_target(t, c)
					end
				end,
			})
		end
	end
	if not debugging then
		local own = util.get("command", root)
		if own then
			table.insert(items, {
				label = "Own command: " .. own,
				key = "command",
				go = function()
					run_custom(own, c, root)
				end,
			})
		end
		table.insert(items, {
			label = "Type a command ...",
			go = function()
				ask_command(c, root)
			end,
		})
		if c.file then
			table.insert(items, {
				label = "Set arguments for " .. vim.fs.basename(c.file) .. " ...",
				go = function()
					ask_args(c)
				end,
			})
			table.insert(items, {
				label = "Edit run.sh  (how this program is built)",
				go = function()
					local spec, err = langs.resolve(c)
					if spec then
						open(spec.script)
					else
						util.notify(err, vim.log.levels.WARN)
					end
				end,
			})
			table.insert(items, {
				label = "Edit " .. c.ft .. ".conf  (how every " .. c.ft .. " file is built)",
				go = function()
					open(langs.conf_path(c.ft))
				end,
			})
		end
	end

	local chosen = util.get("choice", root)
	vim.ui.select(items, {
		prompt = debugging and "Debug: " or "Run: ",
		kind = "devtools", -- init.lua shows this kind at the bottom
		format_item = function(item)
			return item.label .. (item.key and item.key == chosen and "   ← F5" or "")
		end,
	}, function(item)
		if not item then
			return
		end
		if item.key then
			util.set("choice", root, item.key)
		end
		-- let the menu window close first
		vim.schedule(item.go)
	end)
end

-- F5 and F6: do what was picked for this project. Ask only when the project
-- can start an app and nothing has been picked yet.
local function start(debugging)
	local c = context()
	save_files(c)
	local targets, root = projects.find(c)
	local choice = util.get("choice", root)
	local own = util.get("command", root)

	if choice == "command" and own and not debugging then
		return run_custom(own, c, root)
	end
	for _, t in ipairs(targets) do
		if choice == "target:" .. t.name then
			if not debugging then
				return run_target(t, c)
			elseif t.debug then
				return debug_target(t, c)
			end
		end
	end

	local app = vim.iter(targets):any(function(t)
		return t.main and (not debugging or t.debug)
	end)
	if c.file and (choice == "file" or not app) then
		return (debugging and debug_file or run_file)(c)
	end
	menu(c, targets, root, debugging)
end

-- ---- Keys -------------------------------------------------------------------------
function M.run()
	-- inside the result window: run the same thing again
	if vim.b.devtools_terminal and last_run then
		save_files(context())
		return run_in_panel(last_run)
	end
	start(false)
end

function M.debug()
	if debugger.session() then
		require("dap").continue()
	else
		start(true)
	end
end

function M.menu()
	local c = context()
	save_files(c)
	local targets, root = projects.find(c)
	menu(c, targets, root, false)
end

function M.stop()
	if debugger.session() then
		require("dap").terminate()
	elseif not panel.stop() then
		panel.hide()
		debugger.hide()
	end
end

function M.toggle()
	if panel.is_open() then
		panel.hide()
	elseif debugger.view_open() then
		debugger.hide()
	elseif debugger.session() then
		debugger.show()
	elseif not panel.show() then
		util.notify("Nothing has run yet. F5 runs, F7 shows the menu.")
	end
end

function M.setup()
	debugger.setup()

	-- The editor (clangd) gets the same library flags as F5
	vim.api.nvim_create_autocmd({ "LspAttach", "BufWritePost" }, {
		group = vim.api.nvim_create_augroup("DevToolsClangd", { clear = true }),
		callback = function(ev)
			vim.schedule(function()
				if vim.api.nvim_buf_is_valid(ev.buf) then
					libs.teach_clangd(ev.buf, langs.compile_command)
				end
			end)
		end,
	})

	local command = vim.api.nvim_create_user_command
	command("RunFile", M.run, { desc = "Run (F5)" })
	command("RunMenu", M.menu, { desc = "Run menu (F7)" })
	command("DebugFile", M.debug, { desc = "Debug (F6)" })
	command("DevToolsStop", M.stop, { desc = "Stop running/debugging (F4)" })

	-- In a terminal, Shift+F5/F8/F9 arrive as F17/F20/F21
	local function map(modes, keys, fn, desc)
		for _, key in ipairs(keys) do
			vim.keymap.set(modes, key, function()
				if vim.fn.mode() ~= "n" then
					vim.cmd.stopinsert()
				end
				vim.schedule(fn)
			end, { silent = true, desc = desc })
		end
	end
	local function dap(name)
		return function()
			if name:match("^step") and not debugger.session() then
				return util.notify("Not debugging. F9 sets a breakpoint, F6 starts.")
			end
			require("dap")[name]()
		end
	end

	local all = { "n", "i", "t" }
	map(all, { "<F4>" }, M.stop, "Stop run/debug")
	map(all, { "<F5>" }, M.run, "Run")
	map(all, { "<F6>" }, M.debug, "Debug / continue")
	map(all, { "<F7>", "<S-F5>", "<F17>" }, M.menu, "Run menu")
	map(all, { "<F12>" }, M.toggle, "Show/hide results")
	map({ "n", "i" }, { "<F9>" }, dap("toggle_breakpoint"), "Toggle breakpoint")
	map({ "n", "i" }, { "<S-F9>", "<F21>" }, function()
		vim.ui.input({ prompt = "Stop here only if: " }, function(condition)
			if condition and condition ~= "" then
				require("dap").set_breakpoint(condition)
			end
		end)
	end, "Breakpoint with a condition")
	map(all, { "<F10>" }, dap("step_over"), "Debugger step over")
	map(all, { "<F8>" }, dap("step_into"), "Debugger step into")
	map(all, { "<S-F8>", "<F20>" }, dap("step_out"), "Debugger step out")

	vim.keymap.set("n", "<leader>dv", M.toggle, { silent = true, desc = "Show/hide results" })
	vim.keymap.set({ "n", "x" }, "<leader>dh", "<cmd>DapViewHover<CR>", { silent = true, desc = "Value under cursor" })
	vim.keymap.set("n", "<leader>dw", "<cmd>DapViewWatch<CR>", { silent = true, desc = "Watch this expression" })
	vim.keymap.set("n", "<leader>dc", function()
		require("dap").run_to_cursor()
	end, { silent = true, desc = "Run to cursor" })
end

return M
