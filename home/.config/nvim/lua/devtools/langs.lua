-- lua/devtools/langs.lua — how to run ONE FILE of each language
--
-- The commands themselves are in ~/dev/runner/languages/*.conf (see the
-- README.md there). This module reads them, fills in the {placeholders} and
-- writes the run.sh of a program.

local util = require("devtools.util")
local libs = require("devtools.libs")
local q, has = util.q, util.has

local M = {}

local languages = util.runner .. "/languages"

-- ---- Language files -----------------------------------------------------------

local function to_conf(ft, lang)
	local out = {
		"# " .. lang.title .. ": what F5 (run) and F6 (debug) do with a " .. ft .. " file.",
		"# Change anything here. Delete this file to get the default back.",
		"# The {placeholders} are explained in ../README.md",
		"",
	}
	local function add(key, value)
		if value then
			table.insert(out, string.format("%-8s= %s", key, value))
		end
	end
	add("needs", lang.needs)
	add("package", lang.package)
	add("debug", lang.debug)
	table.insert(out, "")
	local function commands(part)
		for _, line in ipairs(part.build or {}) do
			add("build", line)
		end
		add("run", part.run)
	end
	commands(lang)
	for name, section in vim.spairs(lang.sections or {}) do
		vim.list_extend(out, { "", "# Used instead of the lines above when: " .. section.when, "[" .. name .. "]" })
		commands(section)
	end
	return table.concat(out, "\n") .. "\n"
end

local function parse_conf(text)
	local lang = { sections = {} }
	local part = lang
	for line in text:gmatch("[^\n]+") do
		local section = line:match("^%s*%[([%w_]+)%]%s*$")
		local key, value = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
		if section then
			part = {}
			lang.sections[section] = part
		elseif key and value ~= "" then
			if key == "build" then
				part.build = part.build or {}
				table.insert(part.build, value)
			else
				part[key] = value
			end
		end
	end
	return lang
end

local readme = [[
# Runner: what Neovim's F5 and F6 use

- `languages/`  one small file per language with its commands. Edit them.
- `programs/`   one folder per program you ran, in the same layout as your home
  folder. It holds `run.sh` (how it is built and started) and what was built.

Nothing is written beside your own source files. Everything in `programs/` can be
deleted: F5 makes it again.

## Change how ONE program is built
Edit its `run.sh` (F7 -> "Edit run.sh"). F5 and F6 then use your version and never
overwrite it. Delete `run.sh` to go back to automatic.

## Change how a LANGUAGE is built
Edit `languages/<language>.conf` (F7 -> "Edit cpp.conf"). Delete it to get the
default back.

## Add a language
Make `languages/<filetype>.conf` (`:set ft?` shows the filetype), for example:

    needs   = mylang
    package = mylang
    debug   = native
    build   = mylang -g {file} -o {out}
    run     = {out}

- `needs`    programs, separated by spaces; one of them must be installed
- `package`  shown when it is missing
- `debug`    debugger for F6: native (compiled programs), python, node, go, java,
             dotnet, lua, ruby, perl, php, bash, dart. Leave it out for none.
- `build`    may be repeated: one line for each step
- `run`      starts the program

## Placeholders
| Name | Meaning |
|---|---|
| `{file}` `{dir}` `{stem}` | the file, its folder, its name without ending |
| `{root}` | the project folder (the commands start there) |
| `{out}` | the program to build, inside `programs/` |
| `{sources}` `{flags}` `{libs}` | C, C++: all files of the program, and the flags of the libraries it includes |
| `{classes}` `{classpath}` `{source_root}` `{class}` `{flags}` | Java |
| `{target}` | Rust: the cargo target of the file |
| `{project}` | C#, F#: the project folder |
| `{python}` `{javascript}` `{typescript}` `{lua}` `{scala}` `{qml}` | the interpreter that was found |

More flags for one C or C++ program: a comment near its top, `// flags: -lfoo`
]]

local function write(path, text)
	local f = io.open(path, "w")
	if f then
		f:write(text)
		f:close()
	end
end

-- First use: write all language files, so that they can be looked at
local function ensure_files()
	if util.exists(languages) then
		return
	end
	vim.fn.mkdir(languages, "p")
	for ft, lang in pairs(require("devtools.defaults")) do
		write(languages .. "/" .. ft .. ".conf", to_conf(ft, lang))
	end
	if not util.exists(util.runner .. "/README.md") then
		write(util.runner .. "/README.md", readme)
	end
end

function M.conf_path(ft)
	ensure_files()
	local path = languages .. "/" .. ft .. ".conf"
	local default = require("devtools.defaults")[ft]
	if default and not util.exists(path) then
		write(path, to_conf(ft, default))
	end
	return path
end

local function language(ft)
	if not ft:match("^[%w_.+-]+$") then
		return nil
	end
	local path = M.conf_path(ft)
	return util.exists(path) and parse_conf(util.read(path)) or nil
end

-- ---- C and C++ --------------------------------------------------------------
-- A folder is often one small program: compile the file with main() together
-- with its helper files, but never two files that both have a main().
local function has_main(path)
	local text = util.read(path):gsub("//[^\n]*", ""):gsub("/%*.-%*/", "")
	return text:match("%f[%w_]int%s+main%s*%(") ~= nil or text:match("%f[%w_]auto%s+main%s*%(") ~= nil
end

local function c_sources(c)
	local mains, helpers = {}, {}
	for _, ext in ipairs(c.ft == "c" and { "c" } or { "cpp", "cc", "cxx" }) do
		for _, p in ipairs(vim.fn.glob(vim.fn.escape(c.dir, "[]*?{}\\") .. "/*." .. ext, false, true)) do
			if p ~= c.file then
				table.insert(has_main(p) and mains or helpers, p)
			end
		end
	end
	if has_main(c.file) then
		return vim.list_extend({ c.file }, helpers)
	end
	local main = #mains == 1 and mains[1] or nil
	for _, m in ipairs(mains) do
		if vim.fn.fnamemodify(m, ":t:r"):lower() == "main" then
			main = m
		end
	end
	local all = { c.file }
	if main then
		table.insert(all, 1, main)
	end
	return vim.list_extend(all, helpers)
end

-- Extra compiler flags: a comment such as  // flags: -lraylib  near the top
local function extra_flags(file)
	return util.read(file):sub(1, 2000):match("//%s*flags:%s*([^\n]+)") or ""
end

-- ---- Interpreters -------------------------------------------------------------
function M.python(dir)
	for _, venv in ipairs({ ".venv", "venv", "env" }) do
		local found = vim.fs.find(venv .. "/bin/python", { path = dir, upward = true, stop = vim.env.HOME })[1]
		if found then
			return found
		end
	end
	local up = dir
	while up and up ~= "/" and up ~= "." and up ~= vim.env.HOME do
		if has(util.venv(up) .. "/bin/python") then
			return util.venv(up) .. "/bin/python"
		end
		up = vim.fs.dirname(up)
	end
	if vim.env.VIRTUAL_ENV and has(vim.env.VIRTUAL_ENV .. "/bin/python") then
		return vim.env.VIRTUAL_ENV .. "/bin/python"
	end
	return has("python3") and "python3" or "python"
end

local function typescript(c)
	local tsx = vim.fs.find("node_modules/.bin/tsx", { path = c.dir, upward = true })[1]
	return tsx and q(tsx)
		or has("tsx") and "tsx"
		or has("bun") and "bun run"
		or has("deno") and "deno run --allow-all"
		or "node" -- 22.18 and newer run plain TypeScript
end

-- ---- Rust -----------------------------------------------------------------------
-- cargo arguments that select the program the file belongs to
function M.cargo_target(file)
	local root = vim.fs.root(file, "Cargo.toml")
	local rel = root and file:sub(#root + 2) or ""
	local bin = rel:match("^src/bin/([^/]+)%.rs$") or rel:match("^src/bin/([^/]+)/")
	local example = rel:match("^examples/([^/]+)%.rs$") or rel:match("^examples/([^/]+)/")
	return root, bin and ("--bin " .. bin) or example and ("--example " .. example) or ""
end

-- ---- Placeholders ------------------------------------------------------------------
-- prepare[filetype](c, vars): fill `vars` (shell text) and return the name of the
-- section of the .conf file to use, or nil for its first part
local prepare = {}

function prepare.cpp(c, vars)
	local sources = c_sources(c)
	c.main = sources[1]
	local lib = libs.cpp(sources, c)
	c.missing, c.before, c.cflags = lib.missing, lib.before, lib.plain_cflags
	vim.list_extend(sources, lib.extra)
	local extra = extra_flags(c.main)
	vars.flags = lib.cflags
	vars.libs = vim.trim(lib.libs .. " " .. extra)
	vars.sources = table.concat(vim.tbl_map(q, sources), " ")
end
prepare.c = prepare.cpp

function prepare.python(c, vars)
	vars.python = q(M.python(c.dir))
end

function prepare.javascript(_, vars)
	vars.javascript = has("node") and "node" or has("bun") and "bun run" or "deno run --allow-all"
end

function prepare.typescript(c, vars)
	vars.typescript = typescript(c)
end
prepare.javascriptreact = prepare.typescript
prepare.typescriptreact = prepare.typescript

function prepare.lua(_, vars)
	vars.lua = has("lua") and "lua" or "luajit"
end

function prepare.scala(_, vars)
	vars.scala = has("scala-cli") and "scala-cli run" or "scala"
end

function prepare.qml(_, vars)
	vars.qml = has("qml6") and "qml6" or "qml"
end

function prepare.go(c)
	if c.file:match("_test%.go$") then
		return "test"
	elseif vim.fs.root(c.file, "go.mod") then
		return ("\n" .. util.read(c.file)):match("\npackage%s+main%f[%W]") and "module" or "library"
	end
end

function prepare.rust(c, vars)
	local root, target = M.cargo_target(c.file)
	vars.target = target
	return root and "cargo"
end

function prepare.java(c, vars)
	local text = "\n" .. util.read(c.file)
	local package = text:match("\n%s*package%s+([%w_%.]+)%s*;")
	local java = libs.java(c.file, c.root)
	local classes = util.output_path(c.file, "classes")
	vars.classes = q(classes)
	vars.classpath = q(classes .. (java.cp ~= "" and ":" .. java.cp or ""))
	-- the folders com/example belong to the package name
	vars.source_root = q(package and c.dir:sub(1, -(#package + 2)) or c.dir)
	vars.class = q((package and package .. "." or "") .. c.stem)
	vars.flags = java.flags
	c.missing = java.missing and { javafx = java.missing } or nil
	-- a JUnit test class has no main(): the JUnit runner starts it
	return java.junit and not text:match("void%s+main%s*%(") and "test" or nil
end

local function dotnet(ending)
	return function(c, vars)
		local project = vim.fs.root(c.file, function(name)
			return name:match(ending) ~= nil
		end)
		vars.project = project and q(project)
		return project and "project"
	end
end
prepare.cs = dotnet("%.csproj$")
prepare.fsharp = dotnet("%.fsproj$")

function prepare.asm(c)
	local text = util.read(c.file)
	local bare = text:match("%f[%w_]_start%f[^%w_]")
	if text:match("%.globa?l") or not has("nasm") then
		return bare and "gnu" or "gnu_main"
	end
	return not bare and "main" or nil
end
prepare.nasm = prepare.asm

--- Fill {placeholders}; values in vars are ready for the shell
function M.expand(template, vars)
	return (template:gsub("{([%w_]+)}", function(name)
		return vars[name]
	end))
end

function M.variables(c)
	return {
		file = q(c.file),
		dir = q(c.dir),
		root = q(c.root),
		stem = q(vim.fn.fnamemodify(c.file, ":t:r")),
		out = q(util.output_path(c.file)),
	}
end

-- ---- run.sh --------------------------------------------------------------------------
-- Short, readable paths: "$here/..." for built files, relative ones for sources
local function tidy(text, here, root)
	if text:find("'\\''", 1, true) then
		return text -- a path with a quote in it: leave the safe long form
	end
	text = text:gsub("'" .. vim.pesc(here) .. "/([^'\n]*)'", '"$here/%1"')
	text = text:gsub("'" .. vim.pesc(root) .. "/([%w_][^'\n]*)'", function(rest)
		return rest:match("^[%w%._/+-]+$") and rest or "'" .. rest .. "'"
	end)
	text = text:gsub("'" .. vim.pesc(root) .. "'", ".")
	text = text:gsub("'([%w%._/+-]+)'", "%1")
	return (text:gsub(" +", " "):gsub(" \n", "\n"))
end

-- One long compiler line: break it before the interesting parts
local function wrap(command)
	if #command < 90 then
		return command
	end
	return (
		command
			:gsub(" (%$%()", " \\\n    %1")
			:gsub(" (%-o )", " \\\n    %1")
			:gsub(" (%-cp )", " \\\n    %1")
			:gsub(" (%-%-select)", " \\\n    %1")
	)
end

local function make_script(c, build, run)
	local here = util.program_dir(c.main or c.file)
	local text = {
		"#!/bin/sh",
		"# Builds and runs " .. (c.main or c.file),
		"#",
		"# Made by F5 in Neovim. Edit it and F5 / F6 use your version from then on.",
		"# Delete it to go back to automatic.",
		"",
		"set -e",
		'here=$(cd "$(dirname "$0")" && pwd) # this folder: the built files go here',
		"cd " .. q(c.root),
		"",
	}
	local function add(list)
		for _, line in ipairs(list) do
			table.insert(text, wrap(tidy(line, here, c.root)))
		end
		table.insert(text, "")
	end
	if c.before then
		table.insert(text, "# Qt: code made from headers, forms and resources")
		add(c.before)
	end
	if build then
		table.insert(text, "# Build")
		add(build)
		vim.list_extend(
			text,
			{ "# F6 only builds; the debugger starts the program", '[ "$1" = --build-only ] && exit', "" }
		)
	end
	table.insert(text, "# Run")
	add({ run .. ' "$@"' })
	text = table.concat(text, "\n"):gsub("\n+$", "\n")

	-- Changed by hand since we wrote it? Then it belongs to the user.
	local path = here .. "/run.sh"
	if util.exists(path) and vim.fn.sha256(util.read(path)) ~= util.get("script", path) then
		return path, true
	end
	vim.fn.mkdir(here, "p")
	write(path, text)
	util.set("script", path, vim.fn.sha256(text))
	return path, false
end

--- The compiler command of a C or C++ file, for clangd
function M.compile_command(file, ft)
	local dir = vim.fs.dirname(file)
	local c = { file = file, dir = dir, root = vim.fs.root(file, ".git") or dir, ft = ft }
	local lang = language(ft)
	if not lang or not lang.build then
		return nil
	end
	prepare[ft](c, {})
	local command = { ft == "c" and "cc" or "c++" }
	for word in table.concat(lang.build, " "):gmatch("%S+") do
		if word:match("^%-std") or word:match("^%-[DIW]") then
			table.insert(command, word)
		end
	end
	vim.list_extend(command, c.cflags)
	table.insert(command, file)
	return command
end

--- What F5 / F6 need for this file:
--- { script = path of run.sh, build = true, debug = kind, edited = bool, c = c } or nil, reason
function M.resolve(c)
	c.stem = vim.fn.fnamemodify(c.file, ":t:r")
	local ft = c.ft ~= "" and c.ft or vim.fn.fnamemodify(c.file, ":e")
	local lang = language(ft)

	if not lang then
		-- Any other language: a "#!" first line tells how to run the file
		local program = util.read(c.file):match("^#!%s*([^\n]+)")
		if not program then
			local name = ft ~= "" and ft or "this file type"
			return nil,
				"No runner for " .. name .. " yet. Add " .. languages .. "/" .. name .. ".conf (see README.md there)"
		end
		lang = { run = program .. " {file}", sections = {} }
	end

	local needs = vim.split(lang.needs or "", "%s+", { trimempty = true })
	if #needs > 0 and not vim.iter(needs):any(has) then
		return nil, table.concat(needs, " / ") .. " is not installed. Package: " .. (lang.package or needs[1])
	end
	if (ft == "cs" or ft == "fsharp") and vim.fn.system("dotnet --list-sdks") == "" then
		return nil, "Only the .NET runtime is installed. Package: dotnet-sdk"
	end

	local vars = M.variables(c)
	local section = prepare[ft] and prepare[ft](c, vars)
	c.out = util.output_path(c.main or c.file)
	vars.out = q(c.out)
	local part = section and lang.sections[section] or lang
	if not part.run then
		return nil, "No 'run' line in " .. languages .. "/" .. ft .. ".conf"
	end
	local function fill(line)
		return M.expand(line, vars)
	end
	local script, edited = make_script(c, part.build and vim.tbl_map(fill, part.build), fill(part.run))
	return { script = script, build = part.build ~= nil, debug = lang.debug, edited = edited, c = c }
end

ensure_files()

return M
