-- lua/devtools.lua
--
-- Minimal development workflow for Neovim 0.12+:
--   F5      run the current file in a persistent bottom terminal
--   <F4>    stop the current run/debug session
--   F6      start/continue debugging the current file
--   F9      toggle breakpoint
--   F10     step over
--   F8      step into (F11 is full screen in dwl)
--   <S-F8>  step out
--
-- The module intentionally avoids a task-runner and terminal plugin.  The
-- existing Neovim APIs are enough for a small, predictable workflow.

local M = {}

local state = {
	terminal_win = nil,
	terminal_buf = nil,
	terminal_job = nil,
}

local run_dir = vim.fn.stdpath("state") .. "/devtools"

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.INFO, { title = "DevTools" })
end

local function executable(name)
	return vim.fn.executable(name) == 1
end

local function require_executable(name)
	if executable(name) then
		return true
	end
	notify("Required executable not found: " .. name, vim.log.levels.ERROR)
	return false
end

local function current_file()
	local file = vim.api.nvim_buf_get_name(0)
	if file == "" then
		notify("The current buffer has no file", vim.log.levels.ERROR)
		return nil
	end
	return vim.fs.normalize(file)
end

local function current_dir(file)
	return vim.fs.dirname(file)
end

local function project_root(file)
	local root = vim.fs.root(file, {
		".git",
		"Cargo.toml",
		"go.mod",
		"package.json",
		"pyproject.toml",
		"uv.lock",
		"Makefile",
		"CMakeLists.txt",
	})
	return root or current_dir(file)
end

local function shellescape(value)
	return vim.fn.shellescape(value)
end

local function timed_command(command)
	if executable("/usr/bin/time") then
		local format = "\\n[DevTools] Elapsed time: %e s\\n"
		return string.format("/usr/bin/time -f %s sh -c %s", shellescape(format), shellescape(command))
	end
	return command
end

local function is_valid_window(win)
	return win ~= nil and vim.api.nvim_win_is_valid(win)
end

local function is_valid_buffer(buf)
	return buf ~= nil and vim.api.nvim_buf_is_valid(buf)
end

local function ensure_terminal()
	if is_valid_window(state.terminal_win) then
		vim.api.nvim_set_current_win(state.terminal_win)
		return state.terminal_win
	end

	if not is_valid_buffer(state.terminal_buf) then
		state.terminal_buf = vim.api.nvim_create_buf(false, true)
		vim.bo[state.terminal_buf].bufhidden = "hide"
		vim.b[state.terminal_buf].devtools_terminal = true
	end

	vim.cmd("botright split")
	state.terminal_win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(state.terminal_win, state.terminal_buf)
	vim.cmd("resize 12")

	return state.terminal_win
end

local function stop_run_job()
	if state.terminal_job and state.terminal_job > 0 then
		pcall(vim.fn.jobstop, state.terminal_job)
	end
	state.terminal_job = nil
end

local function start_terminal(command, cwd, on_exit, timed)
	ensure_terminal()
	stop_run_job()

	if timed then
		command = timed_command(command)
	end

	-- Create the replacement buffer before deleting the old one. Deleting a
	-- buffer that is currently displayed can cause Neovim to replace or close
	-- the window, which would invalidate state.terminal_win.
	local old_buf = state.terminal_buf
	local new_buf = vim.api.nvim_create_buf(false, true)
	vim.bo[new_buf].bufhidden = "hide"
	vim.b[new_buf].devtools_terminal = true

	if not is_valid_window(state.terminal_win) then
		state.terminal_win = nil
		ensure_terminal()
	end

	vim.api.nvim_win_set_buf(state.terminal_win, new_buf)
	vim.api.nvim_set_current_win(state.terminal_win)
	state.terminal_buf = new_buf

	if is_valid_buffer(old_buf) and old_buf ~= new_buf then
		pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
	end

	state.terminal_job = vim.fn.termopen(command, {
		cwd = cwd,
		on_exit = function(_, code, _)
			state.terminal_job = nil
			if on_exit then
				vim.schedule(function()
					on_exit(code)
				end)
			end
		end,
	})

	if state.terminal_job <= 0 then
		notify("Failed to start terminal job", vim.log.levels.ERROR)
		state.terminal_job = nil
		return false
	end

	vim.cmd("startinsert")
	return true
end

local function file_has_main(path)
	local f = io.open(path, "r")
	if not f then
		return false
	end
	local content = f:read("*a")
	f:close()
	if not content then
		return false
	end
	content = content:gsub("//.-\n", "\n")
	content = content:gsub("/%*.-%*/", "")
	return content:match("%f[%a]int%s+main%s*%(") ~= nil or content:match("%f[%a]auto%s+main%s*%(") ~= nil
end

local function cpp_sources_for_file(file)
	local dir = vim.fs.dirname(file)
	local entries = vim.fn.globpath(dir, "*.cpp", false, true)
	vim.list_extend(entries, vim.fn.globpath(dir, "*.cc", false, true))
	vim.list_extend(entries, vim.fn.globpath(dir, "*.cxx", false, true))

	if #entries <= 1 then
		return { file }
	end

	local helpers = {}
	local mains = {}
	local current_has_main = file_has_main(file)

	for _, p in ipairs(entries) do
		if file_has_main(p) then
			table.insert(mains, p)
		else
			table.insert(helpers, p)
		end
	end

	local compile_sources = {}
	if current_has_main then
		table.insert(compile_sources, file)
		for _, h in ipairs(helpers) do
			if h ~= file then
				table.insert(compile_sources, h)
			end
		end
	else
		local main_candidate = nil
		for _, m in ipairs(mains) do
			local stem = vim.fs.basename(m):lower()
			if stem == "main.cpp" or stem == "main.cc" or stem == "main.cxx" then
				main_candidate = m
				break
			end
		end
		if not main_candidate and #mains == 1 then
			main_candidate = mains[1]
		end

		if main_candidate then
			table.insert(compile_sources, main_candidate)
			for _, h in ipairs(helpers) do
				table.insert(compile_sources, h)
			end
		else
			table.insert(compile_sources, file)
			for _, h in ipairs(helpers) do
				if h ~= file then
					table.insert(compile_sources, h)
				end
			end
		end
	end
	return compile_sources
end

local function c_sources_for_file(file)
	local dir = vim.fs.dirname(file)
	local entries = vim.fn.globpath(dir, "*.c", false, true)

	if #entries <= 1 then
		return { file }
	end

	local helpers = {}
	local mains = {}
	local current_has_main = file_has_main(file)

	for _, p in ipairs(entries) do
		if file_has_main(p) then
			table.insert(mains, p)
		else
			table.insert(helpers, p)
		end
	end

	local compile_sources = {}
	if current_has_main then
		table.insert(compile_sources, file)
		for _, h in ipairs(helpers) do
			if h ~= file then
				table.insert(compile_sources, h)
			end
		end
	else
		local main_candidate = nil
		for _, m in ipairs(mains) do
			local stem = vim.fs.basename(m):lower()
			if stem == "main.c" then
				main_candidate = m
				break
			end
		end
		if not main_candidate and #mains == 1 then
			main_candidate = mains[1]
		end

		if main_candidate then
			table.insert(compile_sources, main_candidate)
			for _, h in ipairs(helpers) do
				table.insert(compile_sources, h)
			end
		else
			table.insert(compile_sources, file)
			for _, h in ipairs(helpers) do
				if h ~= file then
					table.insert(compile_sources, h)
				end
			end
		end
	end
	return compile_sources
end

local function output_path(file, extension)
	vim.fn.mkdir(run_dir, "p")
	local hash = vim.fn.sha256(file):sub(1, 12)
	local stem = vim.fn.fnamemodify(file, ":t:r")
	return string.format("%s/%s-%s%s", run_dir, stem, hash, extension or "")
end

local function java_main_class(file)
	local package_name
	local handle = io.open(file, "r")
	if handle then
		for _ = 1, 80 do
			local line = handle:read("*l")
			if not line then
				break
			end
			package_name = line:match("^%s*package%s+([%w_%.]+)%s*;")
			if package_name then
				break
			end
		end
		handle:close()
	end

	local class_name = vim.fn.fnamemodify(file, ":t:r")
	if package_name then
		return package_name .. "." .. class_name
	end
	return class_name
end

local function typescript_runner(file)
	if executable("tsx") then
		return string.format("tsx %s", shellescape(file))
	end
	if executable("bun") then
		return string.format("bun run %s", shellescape(file))
	end
	if executable("deno") then
		return string.format("deno run --allow-all %s", shellescape(file))
	end
	return nil
end

local function build_run_command(file, ft)
	local out
	local root = project_root(file)

	if ft == "python" then
		if executable("python3") then
			return string.format("python3 %s", shellescape(file))
		end
		if executable("python") then
			return string.format("python %s", shellescape(file))
		end
		return nil, "python3/python is not installed"
	end

	if ft == "javascript" then
		if not require_executable("node") then
			return nil, "node is required for JavaScript"
		end
		return string.format("node %s", shellescape(file))
	end

	if ft == "javascriptreact" then
		local cmd = typescript_runner(file)
		if cmd then
			return cmd
		end
		return nil, "Install tsx, bun, or deno to run JSX"
	end

	if ft == "typescript" or ft == "typescriptreact" then
		local cmd = typescript_runner(file)
		if cmd then
			return cmd
		end
		return nil, "Install tsx, bun, or deno to run TypeScript/TSX"
	end

	if ft == "lua" then
		if not require_executable("lua") then
			return nil, "lua is required"
		end
		return string.format("lua %s", shellescape(file))
	end

	if ft == "c" then
		if not executable("cc") then
			return nil, "cc is required to compile C"
		end
		local sources = c_sources_for_file(file)
		local target = sources[1] or file
		out = output_path(target)
		local escaped = {}
		for _, s in ipairs(sources) do
			table.insert(escaped, shellescape(s))
		end
		return string.format(
			"cc -std=c17 -O0 -g -Wall -Wextra %s -o %s && %s",
			table.concat(escaped, " "),
			shellescape(out),
			shellescape(out)
		)
	end

	if ft == "cpp" then
		if not executable("c++") then
			return nil, "c++ is required to compile C++"
		end
		local sources = cpp_sources_for_file(file)
		local target = sources[1] or file
		out = output_path(target)
		local escaped = {}
		for _, s in ipairs(sources) do
			table.insert(escaped, shellescape(s))
		end
		return string.format(
			"c++ -std=c++20 -O0 -g -Wall -Wextra %s -o %s && %s",
			table.concat(escaped, " "),
			shellescape(out),
			shellescape(out)
		)
	end

	if ft == "rust" then
		if vim.fn.filereadable(root .. "/Cargo.toml") == 1 and executable("cargo") then
			return "cargo run"
		end
		if not require_executable("rustc") then
			return nil, "rustc is required to compile Rust"
		end
		out = output_path(file)
		return string.format("rustc -g %s -o %s && %s", shellescape(file), shellescape(out), shellescape(out))
	end

	if ft == "go" then
		if not require_executable("go") then
			return nil, "go is required"
		end
		if vim.fn.filereadable(root .. "/go.mod") == 1 then
			return "go run ."
		end
		return string.format("go run %s", shellescape(file))
	end

	if ft == "java" then
		if not require_executable("javac") or not require_executable("java") then
			return nil, "javac and java are required"
		end
		local out_dir = output_path(file, "") .. "-classes"
		local main_class = java_main_class(file)
		return string.format(
			"rm -rf %s && mkdir -p %s && javac -g -d %s %s && java -cp %s %s",
			shellescape(out_dir),
			shellescape(out_dir),
			shellescape(out_dir),
			shellescape(file),
			shellescape(out_dir),
			shellescape(main_class)
		)
	end

	if ft == "kotlin" then
		if not require_executable("kotlinc") or not require_executable("java") then
			return nil, "kotlinc and java are required"
		end
		out = output_path(file, ".jar")
		return string.format(
			"kotlinc %s -include-runtime -d %s && java -jar %s",
			shellescape(file),
			shellescape(out),
			shellescape(out)
		)
	end

	if ft == "cs" then
		if
			vim.fs.find(function(name)
				return name:match("%.csproj$") ~= nil
			end, { path = file, upward = true })[1] and executable("dotnet")
		then
			return "dotnet run"
		end
		return nil, "C# F5 expects a .NET project (.csproj) or a custom launch task"
	end

	local direct = {
		bash = "bash",
		sh = "bash",
		zsh = "zsh",
		fish = "fish",
		php = "php",
		ruby = "ruby",
		perl = "perl",
		elixir = "elixir",
		julia = "julia",
		r = "Rscript",
		dart = "dart run",
		swift = "swift",
		zig = "zig run",
		scala = "scala",
		ocaml = "ocaml",
	}

	local program = direct[ft]
	if program then
		local executable_name = program:match("^[^%s]+$")
		if executable_name and not executable(executable_name) then
			return nil, executable_name .. " is required"
		end
		return string.format("%s %s", program, shellescape(file))
	end

	if ft == "haskell" then
		if not require_executable("ghc") then
			return nil, "ghc is required to compile Haskell"
		end
		out = output_path(file)
		return string.format("ghc -O0 -g %s -o %s && %s", shellescape(file), shellescape(out), shellescape(out))
	end

	return nil, "No runner configured for filetype: " .. (ft ~= "" and ft or "<unknown>")
end

local function cargo_package_name(cargo_toml)
	local handle = io.open(cargo_toml, "r")
	if not handle then
		return nil
	end

	local in_package = false
	for _ = 1, 120 do
		local line = handle:read("*l")
		if not line then
			break
		end
		if line:match("^%s*%[package%]%s*$") then
			in_package = true
		elseif in_package then
			local name = line:match('^%s*name%s*=%s*"([^"]+)"')
			if name then
				handle:close()
				return name
			end
			if line:match("^%s*%[") then
				break
			end
		end
	end

	handle:close()
	return nil
end

local function rust_project_binary(file)
	local root = vim.fs.root(file, { "Cargo.toml" })
	if not root then
		return nil
	end

	local relative = file:sub(#root + 2)
	local binary

	if relative == "src/main.rs" then
		binary = cargo_package_name(root .. "/Cargo.toml")
	else
		binary = relative:match("^src/bin/(.+)%.rs$")
	end

	if not binary then
		return nil
	end

	return root .. "/target/debug/" .. binary
end

local function native_debug_binary(ft, file)
	if ft == "c" then
		local sources = c_sources_for_file(file)
		return output_path(sources[1] or file)
	end
	if ft == "cpp" then
		local sources = cpp_sources_for_file(file)
		return output_path(sources[1] or file)
	end
	if ft == "rust" then
		return rust_project_binary(file) or output_path(file)
	end
	return nil
end

local function compile_for_debug(file, ft, done)
	if ft == "c" then
		if not require_executable("cc") then
			return
		end
		local sources = c_sources_for_file(file)
		local target = sources[1] or file
		local out = output_path(target)
		local escaped = {}
		for _, s in ipairs(sources) do
			table.insert(escaped, shellescape(s))
		end
		local cmd = string.format("cc -std=c17 -O0 -g -Wall -Wextra %s -o %s", table.concat(escaped, " "), shellescape(out))
		start_terminal(cmd, current_dir(file), function(code)
			if code == 0 then
				done(out)
			else
				notify("C compilation failed; debugger was not started", vim.log.levels.ERROR)
			end
		end)
		return
	end

	if ft == "cpp" then
		if not require_executable("c++") then
			return
		end
		local sources = cpp_sources_for_file(file)
		local target = sources[1] or file
		local out = output_path(target)
		local escaped = {}
		for _, s in ipairs(sources) do
			table.insert(escaped, shellescape(s))
		end
		local cmd = string.format("c++ -std=c++20 -O0 -g -Wall -Wextra %s -o %s", table.concat(escaped, " "), shellescape(out))
		start_terminal(cmd, current_dir(file), function(code)
			if code == 0 then
				done(out)
			else
				notify("C++ compilation failed; debugger was not started", vim.log.levels.ERROR)
			end
		end)
		return
	end

	if ft == "rust" then
		local root = project_root(file)
		local cargo_binary = rust_project_binary(file)
		if vim.fn.filereadable(root .. "/Cargo.toml") == 1 and cargo_binary then
			if not require_executable("cargo") then
				return
			end
			start_terminal("cargo build", root, function(code)
				if code == 0 then
					done(cargo_binary)
				else
					notify("Cargo build failed; debugger was not started", vim.log.levels.ERROR)
				end
			end)
			return
		end

		if not require_executable("rustc") then
			return
		end
		local out = native_debug_binary(ft, file)
		local cmd = string.format("rustc -g %s -o %s", shellescape(file), shellescape(out))
		start_terminal(cmd, current_dir(file), function(code)
			if code == 0 then
				done(out)
			else
				notify("Rust compilation failed; debugger was not started", vim.log.levels.ERROR)
			end
		end)
		return
	end

	done(nil)
end

local function setup_dap()
	local ok, dap = pcall(require, "dap")
	if not ok then
		return false
	end

	local debugpy = vim.fn.exepath("debugpy-adapter")
	if debugpy ~= "" then
		dap.adapters.python = {
			type = "executable",
			command = debugpy,
		}
		dap.configurations.python = {
			{
				type = "python",
				request = "launch",
				name = "Debug current file",
				program = "${file}",
				cwd = "${workspaceFolder}",
				justMyCode = false,
			},
		}
	end

	local codelldb = vim.fn.exepath("codelldb")
	if codelldb ~= "" then
		dap.adapters.codelldb = {
			type = "executable",
			command = codelldb,
		}

		local native = {
			type = "codelldb",
			request = "launch",
			name = "Debug current file",
			program = function()
				local file = current_file()
				if not file then
					return vim.fn.input("Executable: ", vim.fn.getcwd() .. "/", "file")
				end
				return native_debug_binary(vim.bo.filetype, file)
					or vim.fn.input("Executable: ", vim.fs.dirname(file) .. "/", "file")
			end,
			cwd = "${workspaceFolder}",
			stopOnEntry = false,
		}

		dap.configurations.c = { vim.deepcopy(native) }
		dap.configurations.cpp = { vim.deepcopy(native) }
		dap.configurations.rust = { vim.deepcopy(native) }
	end

	local dlv = vim.fn.exepath("dlv")
	if dlv ~= "" then
		dap.adapters.delve = {
			type = "server",
			port = "${port}",
			executable = {
				command = dlv,
				args = { "dap", "-l", "127.0.0.1:${port}" },
			},
		}
		dap.configurations.go = {
			{
				type = "delve",
				name = "Debug current file",
				request = "launch",
				program = "${file}",
			},
			{
				type = "delve",
				name = "Debug package",
				request = "launch",
				program = "${workspaceFolder}",
			},
		}
	end

	local js_debug = vim.fn.exepath("js-debug-adapter")
	if js_debug ~= "" then
		dap.adapters["pwa-node"] = {
			type = "server",
			host = "127.0.0.1",
			port = "${port}",
			executable = {
				command = js_debug,
				args = { "${port}" },
			},
		}

		local js_config = {
			type = "pwa-node",
			request = "launch",
			name = "Debug current file",
			program = "${file}",
			cwd = "${workspaceFolder}",
			console = "integratedTerminal",
			sourceMaps = true,
		}

		dap.configurations.javascript = { vim.deepcopy(js_config) }
		dap.configurations.javascriptreact = { vim.deepcopy(js_config) }
		dap.configurations.typescript = { vim.deepcopy(js_config) }
		dap.configurations.typescriptreact = { vim.deepcopy(js_config) }
	end

	local netcoredbg = vim.fn.exepath("netcoredbg")
	if netcoredbg ~= "" then
		dap.adapters.coreclr = {
			type = "executable",
			command = netcoredbg,
			args = { "--interpreter=vscode" },
		}
		dap.configurations.cs = {
			{
				type = "coreclr",
				name = "Launch .NET DLL",
				request = "launch",
				program = function()
					return vim.fn.input("Path to DLL: ", vim.fn.getcwd() .. "/bin/Debug/", "file")
				end,
			},
		}
	end

	return true
end

local function open_dap_view()
	pcall(vim.cmd, "DapViewOpen")
end

local function close_dap_view()
	pcall(vim.cmd, "DapViewClose")
end

local function start_debug()
	local dap = require("dap")
	local ft = vim.bo.filetype
	local file = current_file()
	if not file then
		return
	end

	-- Native single-file languages need a debug build first.
	if ft == "c" or ft == "cpp" or ft == "rust" then
		compile_for_debug(file, ft, function(_)
			dap.continue()
		end)
		return
	end

	dap.continue()
end

function M.run_file()
	local file = current_file()
	if not file then
		return
	end

	local command, err = build_run_command(file, vim.bo.filetype)
	if not command then
		notify(err or "No runner available", vim.log.levels.ERROR)
		return
	end

	start_terminal(command, project_root(file), nil, true)
end

function M.stop()
	stop_run_job()

	local dap = package.loaded.dap
	if dap and dap.session() then
		pcall(dap.terminate)
	end
end

function M.debug()
	-- Adapters may have been installed with :ToolsInstall after startup.
	setup_dap()

	local ok = pcall(require, "dap")
	if not ok then
		notify("nvim-dap is not available", vim.log.levels.ERROR)
		return
	end
	open_dap_view()
	start_debug()
end

function M.toggle_breakpoint()
	require("dap").toggle_breakpoint()
end

function M.setup()
	local dap_ok = setup_dap()
	if dap_ok then
		local dap = require("dap")
		dap.listeners.after.event_initialized["devtools-dap-view"] = open_dap_view
		dap.listeners.before.event_terminated["devtools-dap-view"] = close_dap_view
		dap.listeners.before.event_exited["devtools-dap-view"] = close_dap_view
	end

	vim.api.nvim_create_user_command("RunFile", M.run_file, {
		desc = "Run current file in the bottom terminal",
	})

	vim.api.nvim_create_user_command("DebugFile", M.debug, {
		desc = "Debug current file",
	})

	vim.api.nvim_create_user_command("DevToolsStop", M.stop, {
		desc = "Stop running/debugging process",
	})

	local map = vim.keymap.set

	map("n", "<F5>", M.run_file, {
		silent = true,
		desc = "Run current file",
	})

	map("n", "<F4>", M.stop, {
		silent = true,
		desc = "Stop run/debug session",
	})

	map("n", "<F6>", M.debug, {
		silent = true,
		desc = "Start/continue debugging",
	})

	map("n", "<F9>", M.toggle_breakpoint, {
		silent = true,
		desc = "Toggle breakpoint",
	})

	map("n", "<F10>", function()
		require("dap").step_over()
	end, {
		silent = true,
		desc = "Debugger step over",
	})

	map("n", "<F8>", function()
		require("dap").step_into()
	end, {
		silent = true,
		desc = "Debugger step into",
	})

	map("n", "<S-F8>", function()
		require("dap").step_out()
	end, {
		silent = true,
		desc = "Debugger step out",
	})

	map("n", "<leader>dv", open_dap_view, {
		silent = true,
		desc = "Debugger view",
	})
end

return M
