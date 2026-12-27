-- lua/devtools/util.lua — small helpers shared by the devtools modules

local M = {}

M.state_dir = vim.fn.stdpath("state") .. "/devtools" -- remembered choices
M.runner = vim.g.devtools_runner or (vim.env.HOME .. "/dev/runner") -- language files and built programs

function M.notify(msg, level)
	vim.notify(msg, level or vim.log.levels.INFO, { title = "DevTools" })
end

function M.err(msg)
	M.notify(msg, vim.log.levels.ERROR)
end

function M.has(name)
	return vim.fn.executable(name) == 1
end

function M.exists(path)
	return vim.uv.fs_stat(path) ~= nil
end

function M.q(value)
	return vim.fn.shellescape(value)
end

function M.read(path)
	local f = io.open(path, "r")
	if not f then
		return ""
	end
	local text = f:read("*a") or ""
	f:close()
	return text
end

-- JSON that may hold comments or trailing commas (VS Code files, deno.jsonc)
function M.decode(text)
	local opts = { luanil = { object = true, array = true }, skip_comments = true }
	local ok, data = pcall(vim.json.decode, text, opts)
	if not ok then
		ok, data = pcall(vim.json.decode, (text:gsub(",(%s*[}%]])", "%1")), opts)
	end
	if not ok then
		error(data, 0)
	end
	return data
end

function M.read_json(path)
	if not M.exists(path) then
		return nil
	end
	local ok, data = pcall(M.decode, M.read(path))
	return ok and type(data) == "table" and data or nil
end

-- The folder of one program (or project), in the same layout as the home folder:
-- ~/code/a.cpp  ->  ~/dev/runner/programs/code/a.cpp/
function M.program_dir(path)
	local home = vim.env.HOME .. "/"
	local rel = vim.startswith(path, home) and path:sub(#home + 1) or path:gsub("^/", "")
	return M.runner .. "/programs/" .. rel
end

-- A file in that folder; without a name: the program itself
function M.output_path(file, name)
	name = name or vim.fn.fnamemodify(file, ":t:r"):gsub("[^%w_.-]", "_")
	return M.program_dir(file) .. "/" .. name
end

-- Python packages for a project, kept outside of its folder
function M.venv(dir)
	return M.program_dir(dir) .. "/python-packages"
end

-- ---- Choices remembered between sessions -----------------------------------
local store_file = M.state_dir .. "/choices.json"
local store

local function load_store()
	store = store or M.read_json(store_file) or {}
	return store
end

function M.get(kind, key)
	return (load_store()[kind] or {})[key]
end

function M.set(kind, key, value)
	-- read again: another Neovim may have written since
	store = M.read_json(store_file) or {}
	store[kind] = store[kind] or {}
	store[kind][key] = value
	vim.fn.mkdir(M.state_dir, "p")
	local f = io.open(store_file, "w")
	if f then
		f:write(vim.json.encode(store))
		f:close()
	end
end

return M
