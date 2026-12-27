-- lua/devtools/debug.lua — debuggers (nvim-dap) and the debug window
--
-- Adapters come from Mason (:ToolsInstall). They are looked up when F6 is
-- pressed, so a newly installed one works without restarting Neovim.

local util = require("devtools.util")
local langs = require("devtools.langs")
local panel = require("devtools.panel")

local M = {}

local mason = vim.fn.stdpath("data") .. "/mason"

local function rdbg()
	local path = vim.fn.exepath("rdbg")
	if path ~= "" then
		return path
	end
	return vim.fn.glob(vim.env.HOME .. "/.local/share/gem/ruby/*/bin/rdbg", false, true)[1]
end

-- ---- Adapters: name -> function returning the adapter, or nil if missing ------
local function exe(command, args)
	return function()
		local path = vim.fn.exepath(command)
		return path ~= "" and { type = "executable", command = path, args = args } or nil
	end
end

local adapters = {
	python = exe("debugpy-adapter"),
	codelldb = exe("codelldb"),
	gdb = exe("gdb", { "--interpreter=dap" }),
	go = function()
		local dlv = vim.fn.exepath("dlv")
		return dlv ~= ""
				and {
					type = "server",
					port = "${port}",
					executable = { command = dlv, args = { "dap", "-l", "127.0.0.1:${port}" } },
				}
			or nil
	end,
	["pwa-node"] = function()
		local js = vim.fn.exepath("js-debug-adapter")
		return js ~= ""
				and {
					type = "server",
					host = "127.0.0.1",
					port = "${port}",
					executable = { command = js, args = { "${port}", "127.0.0.1" } },
				}
			or nil
	end,
	coreclr = exe("netcoredbg", { "--interpreter=vscode" }),
	php = exe("php-debug-adapter"),
	perl = exe("perl-debug-adapter"),
	bash = exe("bash-debug-adapter"),
	dart = exe("dart", { "debug_adapter" }),
	flutter = exe("flutter", { "debug_adapter" }),
	-- rdbg runs in its own terminal, so that the program can print and read input
	ruby = function()
		local path = rdbg()
		return path
			and function(callback, config)
				local probe = assert(vim.uv.new_tcp())
				probe:bind("127.0.0.1", 0)
				local port = probe:getsockname().port
				probe:close()
				local cmd = { path, "--open", "--host", "127.0.0.1", "--port", tostring(port), "-c", "--", "ruby" }
				table.insert(cmd, config.script)
				vim.list_extend(cmd, config.args or {})
				local buf = vim.api.nvim_create_buf(false, true)
				vim.b[buf]["dap-type"] = "ruby"
				vim.api.nvim_buf_call(buf, function()
					vim.fn.jobstart(cmd, { term = true, cwd = config.cwd, env = config.env })
				end)
				M.own_terminal = buf
				callback({ type = "server", host = "127.0.0.1", port = port, options = { max_retries = 40 } })
			end
	end,
	["lua-local"] = function()
		local ext = mason .. "/share/local-lua-debugger-vscode"
		return util.exists(ext)
				and {
					type = "executable",
					command = "node",
					args = { ext .. "/extension/debugAdapter.js" },
					enrich_config = function(config, on_config)
						config = vim.deepcopy(config)
						config.extensionPath = ext
						on_config(config)
					end,
				}
			or nil
	end,
	java = function()
		return function(callback)
			local client = vim.lsp.get_clients({ name = "jdtls" })[1]
			if not client then
				return util.err("The Java language server is not running")
			end
			client:request(
				"workspace/executeCommand",
				{ command = "vscode.java.startDebugSession" },
				function(err, port)
					if err then
						return util.err("Java debugger: " .. err.message)
					end
					callback({ type = "server", host = "127.0.0.1", port = port })
				end
			)
		end
	end,
}

-- Names used in VS Code's launch.json
local aliases = {
	debugpy = "python",
	node = "pwa-node",
	["pwa-extensionHost"] = "pwa-node",
	lldb = "codelldb",
	["lldb-dap"] = "codelldb",
	cppdbg = "codelldb",
	delve = "go",
	rdbg = "ruby",
	bashdb = "bash",
	dotnet = "coreclr",
}

local function ensure_adapter(name)
	local dap = require("dap")
	if dap.adapters[name] then
		return true
	end
	local make = adapters[name]
	local adapter = make and make()
	if adapter then
		if type(adapter) == "table" then
			adapter.options = { initialize_timeout_sec = 20 } -- the first start can be slow
		end
		dap.adapters[name] = adapter
		return true
	end
	return false
end

-- ---- Start -----------------------------------------------------------------------
--- Start a debugger configuration; opts: root, env, no_debug
function M.start(config, opts)
	config = vim.deepcopy(config)
	config.type = aliases[config.type] or config.type
	if config.type == "codelldb" and not ensure_adapter("codelldb") then
		config.type = "gdb" -- gdb speaks the same protocol
	end
	if not ensure_adapter(config.type) then
		util.err("Debugger '" .. tostring(config.type) .. "' is not installed. Run :ToolsInstall")
		return
	end
	config.name = config.name or "Debug"
	config.cwd = config.cwd or opts.root
	if opts.env then
		config.env = vim.tbl_extend("keep", config.env or {}, opts.env)
	end
	if config.type == "python" and config.request == "launch" and not (config.python or config.pythonPath) then
		config.python = vim.fn.exepath(langs.python(config.cwd))
	end
	if opts.no_debug then
		config.noDebug = true
	end
	panel.hide()
	require("dap").run(config)
end

-- Build in the panel first; start only when that worked
function M.build_then(build, cwd, env, next_step)
	if not build then
		return next_step()
	end
	panel.run({
		cmd = build,
		title = "build: " .. build,
		cwd = cwd,
		env = env,
		on_exit = function(code)
			if code == 0 then
				next_step()
			else
				util.err("Build failed, so the debugger was not started. Enter on a line jumps to the error.")
			end
		end,
	})
end

-- ---- One file: configuration for each kind of debugger -------------------------------
-- fn(c, args, start): c = file context, start(config) launches it
local kinds = {}

function kinds.native(c, args, start)
	local program = c.out
	local root = c.ft == "rust" and langs.cargo_target(c.file)
	if root then
		local out = vim.system(
			{ "cargo", "metadata", "--no-deps", "--format-version", "1" },
			{ cwd = root, text = true }
		)
			:wait()
		local ok, meta = pcall(vim.json.decode, out.stdout or "")
		if not ok then
			return util.err("cargo metadata failed: " .. (out.stderr or ""))
		end
		local fallback
		program = nil
		for _, package in ipairs(meta.packages) do
			for _, target in ipairs(package.targets) do
				local kind = target.kind[1]
				if kind == "bin" or kind == "example" then
					local path = meta.target_directory
						.. "/debug/"
						.. (kind == "example" and "examples/" or "")
						.. target.name
					if target.src_path == c.file then
						program = path
					elseif kind == "bin" and vim.fs.dirname(package.manifest_path) == root then
						fallback = fallback or path
					end
				end
			end
		end
		program = program or fallback
		if not program then
			return util.err("This crate is a library: it has no program to debug")
		end
	end
	start({ type = "codelldb", request = "launch", program = program, args = args, stopOnEntry = false })
end

function kinds.python(c, args, start)
	start({
		type = "python",
		request = "launch",
		program = c.file,
		args = args,
		console = "integratedTerminal",
		justMyCode = false,
	})
end

function kinds.node(c, args, start)
	local config = {
		type = "pwa-node",
		request = "launch",
		program = c.file,
		args = args,
		console = "integratedTerminal",
		sourceMaps = true,
		skipFiles = { "<node_internals>/**" },
	}
	if c.ft ~= "javascript" then
		local tsx = vim.fs.find("node_modules/.bin/tsx", { path = c.dir, upward = true })[1]
			or (util.has("tsx") and "tsx")
		if tsx then
			config.runtimeExecutable = tsx
		elseif c.ft ~= "typescript" then
			return util.err("Debugging JSX files needs tsx: npm install -D tsx")
		end
	end
	start(config)
end

function kinds.go(c, args, start)
	local test = c.file:match("_test%.go$") ~= nil
	local module = vim.fs.root(c.file, "go.mod") ~= nil
	start({
		type = "go",
		request = "launch",
		mode = test and "test" or "debug",
		program = (test or module) and c.dir or c.file,
		args = args,
		outputMode = "remote",
		output = util.output_path(c.file, "debug-build"), -- not beside the sources
	})
end

-- The dll of a .NET project, newest build first
local function find_dll(project)
	local dir, name = vim.fs.dirname(project), vim.fn.fnamemodify(project, ":t:r")
	name = util.read(project):match("<AssemblyName>([^<]+)</AssemblyName>") or name
	local found = vim.fn.glob(vim.fn.escape(dir, "[]*?{}\\") .. "/bin/Debug/**/" .. name .. ".dll", false, true)
	table.sort(found, function(a, b)
		return vim.fn.getftime(a) > vim.fn.getftime(b)
	end)
	return found[1]
end

function kinds.dotnet(c, args, start)
	local project = vim.fs.find(function(name)
		return name:match("%.[cf]sproj$") ~= nil
	end, { path = c.dir, upward = true })[1]
	if not project then
		return util.err("Debugging C#/F# needs a project: dotnet new console")
	end
	M.build_then("dotnet build " .. util.q(project), vim.fs.dirname(project), nil, function()
		start({ type = "coreclr", request = "launch", program = find_dll(project), args = args })
	end)
end

function kinds.java(c, args, start)
	local client = vim.lsp.get_clients({ name = "jdtls" })[1]
	if not client then
		return util.err("The Java language server is not running yet. Open the .java file and wait a few seconds.")
	end
	local function command(name, arguments, callback)
		client:request("workspace/executeCommand", { command = name, arguments = arguments }, function(err, result)
			if err then
				return util.err("Java: " .. err.message)
			end
			callback(result)
		end)
	end
	command("vscode.java.resolveMainClass", nil, function(mains)
		if not mains or #mains == 0 then
			return util.err("No main() found yet. The Java server may still be loading; try again in a moment.")
		end
		local main = mains[1]
		for _, m in ipairs(mains) do
			if m.filePath == c.file then
				main = m
			end
		end
		-- a file outside of any project has no project name
		local project = type(main.projectName) == "string" and main.projectName or ""
		command("vscode.java.resolveClasspath", { main.mainClass, project }, function(paths)
			start({
				type = "java",
				request = "launch",
				mainClass = main.mainClass,
				projectName = project,
				modulePaths = paths[1],
				classPaths = paths[2],
				args = table.concat(args, " "),
				console = "integratedTerminal",
			})
		end)
	end)
end

function kinds.lua(c, args, start)
	start({
		type = "lua-local",
		request = "launch",
		program = { lua = util.has("luajit") and "luajit" or "lua", file = c.file },
		args = args,
	})
end

function kinds.ruby(c, args, start)
	start({ type = "ruby", request = "attach", localfs = true, script = c.file, args = args })
end

function kinds.perl(c, args, start)
	vim.fn.system({ "perl", "-MPadWalker", "-e1" })
	if vim.v.shell_error ~= 0 then
		return util.err("The Perl debugger needs the package perl-padwalker")
	end
	start({ type = "perl", request = "launch", program = c.file, args = args, stopOnEntry = false })
end

function kinds.php(c, args, start)
	start({
		type = "php",
		request = "launch",
		port = 9003,
		program = c.file,
		args = args,
		runtimeArgs = { "-dxdebug.mode=debug", "-dxdebug.start_with_request=yes" },
	})
end

function kinds.dart(c, args, start)
	local spec = vim.fs.root(c.file, "pubspec.yaml")
	local flutter = spec and util.read(spec .. "/pubspec.yaml"):match("\nflutter:") ~= nil
	start({
		type = flutter and "flutter" or "dart",
		request = "launch",
		program = flutter and spec .. "/lib/main.dart" or c.file,
		args = args,
	})
end

function kinds.bash(c, args, start)
	local ext = mason .. "/packages/bash-debug-adapter/extension"
	start({
		type = "bash",
		request = "launch",
		program = c.file,
		file = c.file,
		args = args,
		env = vim.empty_dict(),
		pathBashdb = ext .. "/bashdb_dir/bashdb",
		pathBashdbLib = ext .. "/bashdb_dir",
		pathBash = "bash",
		pathCat = "cat",
		pathMkfifo = "mkfifo",
		pathPkill = "pkill",
		terminalKind = "integrated",
	})
end

--- Debug one file. `spec` is the result of langs.resolve()
function M.file(spec, args, opts)
	local kind = kinds[spec.debug or ""]
	if not kind then
		util.err("No debugger for " .. spec.c.ft .. " here. F5 runs it.")
		return
	end
	local function start(config)
		config.name = config.name or vim.fs.basename(spec.c.file)
		M.start(config, opts)
	end
	-- Java is compiled by its language server
	local build = spec.debug ~= "java" and spec.build and "sh " .. util.q(spec.script) .. " --build-only" or nil
	M.build_then(build, opts.root, opts.env, function()
		kind(spec.c, args, start)
	end)
end

--- Debug a project target (see projects.lua)
function M.target(target, opts)
	M.build_then(target.build, target.cwd, opts.env, function()
		local config = target.debug()
		if config.project then
			config.program = find_dll(config.project)
			config.project = nil
		end
		M.start(config, vim.tbl_extend("force", opts, { root = target.cwd }))
	end)
end

-- ---- Window ------------------------------------------------------------------------------
function M.session()
	local dap = package.loaded.dap
	return dap and dap.session() or nil
end

function M.view_open()
	local state = package.loaded["dap-view.state"]
	return state ~= nil and state.winnr ~= nil and vim.api.nvim_win_is_valid(state.winnr)
end

function M.show()
	require("dap-view").open()
end

function M.hide()
	if package.loaded["dap-view"] then
		require("dap-view").close(true)
	end
end

function M.setup()
	local dap = require("dap")
	require("dap-view").setup({
		winbar = {
			sections = { "scopes", "watches", "breakpoints", "threads", "repl" },
			default_section = "scopes",
			base_sections = { -- shorter names, so that the buttons fit beside them
				scopes = { label = "Vars", keymap = "S" },
				watches = { label = "Watch", keymap = "W" },
				breakpoints = { label = "Breaks", keymap = "B" },
				threads = { label = "Stack", keymap = "T" },
				repl = { label = "REPL", keymap = "R" },
			},
			controls = { -- clickable buttons, like VS Code's bar
				enabled = true,
				buttons = { "play", "step_over", "step_into", "step_out", "terminate" },
			},
		},
		windows = { size = 0.33, terminal = { size = 0.4, position = "right" } },
		virtual_text = { enabled = true, position = "eol" }, -- values beside the code
	})

	for name, icon in pairs({
		DapBreakpoint = { "●", "DiagnosticError" },
		DapBreakpointCondition = { "◆", "DiagnosticWarn" },
		DapLogPoint = { "◇", "DiagnosticInfo" },
		DapBreakpointRejected = { "○", "Comment" },
		DapStopped = { "▶", "DiagnosticOk", "Visual" },
	}) do
		vim.fn.sign_define(name, { text = icon[1], texthl = icon[2], linehl = icon[3] or "", numhl = "" })
	end

	dap.listeners.after.event_initialized["devtools"] = function(session)
		if session.config.type == "ruby" then
			session.term_buf = M.own_terminal
		end
		M.show()
	end
	-- rdbg and bashdb always stop on the first line. Go on to the first breakpoint,
	-- unless there is one on that very line.
	dap.listeners.after.event_stopped["devtools"] = function(session)
		local kind = session.config.type
		if session.devtools_started or not (kind == "ruby" or kind == "bash") then
			return
		end
		session.devtools_started = true
		local tries = 0
		local function go_on()
			tries = tries + 1
			local frame = session.current_frame
			if not (frame and frame.scopes) and tries < 40 then
				return vim.defer_fn(go_on, 50) -- the position is not known yet
			end
			if dap.session() ~= session or not frame then
				return
			end
			for buf, list in pairs(require("dap.breakpoints").get()) do
				local same = frame.source and vim.api.nvim_buf_get_name(buf) == frame.source.path
				for _, bp in ipairs(same and list or {}) do
					if bp.line == frame.line then
						return
					end
				end
			end
			dap.continue()
		end
		vim.defer_fn(go_on, 50)
	end

	-- Some debuggers (codelldb) open the program's terminal after the window is shown
	local function show_terminal(session)
		vim.schedule(function()
			local state = require("dap-view.state")
			local shown = state.term_winnr and vim.api.nvim_win_is_valid(state.term_winnr)
			if session.term_buf and vim.api.nvim_buf_is_valid(session.term_buf) and M.view_open() and not shown then
				M.show()
			end
		end)
	end
	for _, event in ipairs({ "configurationDone", "event_process", "event_stopped", "event_continued" }) do
		dap.listeners.after[event]["devtools-terminal"] = show_terminal
	end
	dap.listeners.before.event_terminated["devtools-terminal"] = show_terminal

	-- The window stays open at the end, so that the output can be read
	dap.listeners.after.event_exited["devtools"] = function(_, body)
		local code = body and body.exitCode or 0
		util.notify("Program ended, exit code " .. code, code == 0 and vim.log.levels.INFO or vim.log.levels.WARN)
	end
	dap.listeners.before.event_terminated["devtools"] = function(session)
		-- debuggers without a terminal print into the REPL section
		if not session.term_buf and M.view_open() then
			vim.schedule(function()
				pcall(vim.cmd, "DapViewShow repl")
			end)
		end
	end
end

return M
