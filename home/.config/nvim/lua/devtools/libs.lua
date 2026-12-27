-- lua/devtools/libs.lua — finds the libraries a file uses
--
--   C / C++     #include <...>  ->  compiler flags of the installed library
--               (Qt also gets its moc / uic / rcc steps)
--   Python, JavaScript, Go      ->  imports that are not installed yet
--   Java        jars of the project, JavaFX
-- A library that is not recognised can still be given by hand, in a comment
-- near the top of a C or C++ file:   // flags: -lfoo

local util = require("devtools.util")
local q, exists = util.q, util.exists

local M = {}

local function glob(pattern)
	return vim.fn.glob(pattern, true, true)
end

local function esc(path)
	return vim.fn.escape(path, "[]*?{}\\ ")
end

local function output(cmd)
	local ok, r = pcall(function()
		return vim.system(cmd, { text = true }):wait(5000)
	end)
	return ok and r.code == 0 and vim.trim(r.stdout or "") or nil
end

local function lines(cmd)
	local out = output(cmd)
	return out and out ~= "" and vim.split(out, "\n") or {}
end

local cache = {}
local function cached(key, fn)
	if cache[key] == nil then
		cache[key] = fn() or false
	end
	return cache[key] or nil
end

local function pc_exists(name)
	return cached("pc:" .. name, function()
		return output({ "pkg-config", "--exists", name }) ~= nil
	end)
end

-- ---- C and C++ --------------------------------------------------------------------

-- Headers that need more than "ask the package they came from"
local special = {
	{ "^GL/glu%.h$", { "glu" } },
	{ "^GL/gl%.h$", { "gl" } },
	{ "^GLES3/", { "glesv2" } },
	{ "^EGL/", { "egl" } },
	{ "^n?curses%.h$", { "ncursesw" } },
	{ "^panel%.h$", { "panelw", "ncursesw" } },
	{ "^menu%.h$", { "menuw", "ncursesw" } },
	{ "^form%.h$", { "formw", "ncursesw" } },
	{ "^SFML/Graphics", { "sfml-graphics", "sfml-window", "sfml-system" } },
	{ "^SFML/Window", { "sfml-window", "sfml-system" } },
	{ "^SFML/Audio", { "sfml-audio", "sfml-system" } },
	{ "^SFML/Network", { "sfml-network", "sfml-system" } },
	{ "^SFML/", { "sfml-system" } },
	{ "^gst/", { "gstreamer-1.0" } },
	{ "^glib%.h$", { "glib-2.0" } },
	{ "^gio/", { "gio-2.0" } },
}

-- Arch packages to name when a header is not on this computer
local packages = {
	{ "^SFML/", "sfml" },
	{ "^SDL3/SDL_mixer", "sdl3_mixer" },
	{ "^SDL3/", "sdl3" },
	{ "^SDL2/SDL_image", "sdl2_image" },
	{ "^SDL2/SDL_ttf", "sdl2_ttf" },
	{ "^SDL2/SDL_mixer", "sdl2_mixer" },
	{ "^SDL2?/?SDL", "sdl2-compat" },
	{ "^raylib", "raylib" },
	{ "^allegro5/", "allegro" },
	{ "^glm/", "glm" },
	{ "^GLFW/", "glfw" },
	{ "^GL/glew", "glew" },
	{ "^GL/freeglut", "freeglut" },
	{ "^GL/glut", "freeglut" },
	{ "^imgui", "imgui" },
	{ "^FL/", "fltk" },
	{ "^wx/", "wxwidgets-gtk3" },
	{ "^gtk/", "gtk4" },
	{ "^gtkmm", "gtkmm-4.0" },
	{ "^boost/", "boost" },
	{ "^Eigen/", "eigen" },
	{ "^opencv2/", "opencv" },
	{ "^fmt/", "fmt" },
	{ "^spdlog/", "spdlog" },
	{ "^nlohmann/", "nlohmann-json" },
	{ "^gtest/", "gtest" },
	{ "^catch2/", "catch2" },
	{ "^curl/", "curl" },
	{ "^sqlite3", "sqlite" },
	{ "^mysql", "mariadb-libs" },
	{ "^libpq", "postgresql-libs" },
	{ "^gmp", "gmp" },
	{ "^box2d/", "box2d" },
	{ "^ftxui/", "ftxui" },
	{ "^asio", "asio" },
	{ "^Qt", "qt6-base (or the qt6-... package of that module)" },
	{ "^Q[A-Z]", "qt6-base (or the qt6-... package of that class)" },
}

local function strip_comments(text)
	return (text:gsub("/%*.-%*/", ""):gsub("//[^\n]*", ""))
end

-- Follow #include "..." from the sources; collect <...> on the way
local function scan(sources, include_dirs)
	local system, seen, headers, extra = {}, {}, {}, {}
	local known = {}
	for _, s in ipairs(sources) do
		known[s] = true
	end
	local todo = vim.list_extend({}, sources)
	while #todo > 0 do
		local file = table.remove(todo)
		if not seen[file] then
			seen[file] = true
			local text = strip_comments(util.read(file))
			for open, name in text:gmatch('#%s*include%s*([<"])([^>"\n]+)[>"]') do
				local found
				for _, dir in ipairs(vim.list_extend(open == '"' and { vim.fs.dirname(file) } or {}, include_dirs)) do
					local path = vim.fs.normalize(vim.fs.joinpath(dir, name))
					if exists(path) then
						found = path
						break
					end
				end
				if not found then
					system[name] = true
				elseif not seen[found] then
					table.insert(todo, found)
					table.insert(headers, found)
					-- lib/shape.h is used: lib/shape.cpp (or src/shape.cpp) belongs to the program
					local stem = vim.fn.fnamemodify(found, ":t:r")
					local dir = vim.fs.dirname(found)
					for _, d in ipairs({ dir, vim.fs.dirname(dir) .. "/src" }) do
						for _, ext in ipairs({ "cpp", "cc", "cxx", "c" }) do
							local source = d .. "/" .. stem .. "." .. ext
							if exists(source) and not known[source] then
								known[source] = true
								table.insert(extra, source)
								table.insert(todo, source)
							end
						end
					end
				end
			end
		end
	end
	return system, headers, extra
end

local function is_standard(header)
	return header:match("^bits/")
		or header:match("^sys/")
		or #glob("/usr/include/c++/*/" .. header) > 0
		or #glob("/usr/lib/gcc/*/*/include/" .. header) > 0
end

-- <QPushButton>, <QtWidgets/QPushButton>, <QtWidgets>  ->  Qt6Widgets
local function qt_module(header)
	local module = header:match("^Qt(%u%w*)/") or header:match("^Qt(%u%w*)$")
	if not (module or header:match("^Q%u") or header:match("^q%w+%.h$")) then
		return nil
	end
	for _, qt in ipairs({ { "/usr/include/qt6", "Qt6" }, { "/usr/include/qt", "Qt5" } }) do
		if module and exists(qt[1] .. "/Qt" .. module) and pc_exists(qt[2] .. module) then
			return qt[2] .. module
		end
		for _, path in ipairs(not module and glob(qt[1] .. "/*/" .. header) or {}) do
			local name = qt[2] .. (path:match("/Qt(%w+)/[^/]+$") or "")
			if pc_exists(name) then
				return name
			end
		end
	end
end

-- Which installed library does a header belong to? Asks pacman, so that any
-- library works. Returns pkg-config names, or plain -l flags, or nil.
local function library_of(header)
	local paths = glob("/usr/include/" .. header)
	vim.list_extend(paths, glob("/usr/include/*/" .. header))
	if #paths == 0 then
		return nil
	end
	local simple = function(name)
		return (name:lower():gsub("^lib", ""):gsub("[%d%.%-_+]", ""))
	end
	local wanted = { [simple(vim.fn.fnamemodify(header, ":t:r"))] = true }
	if header:match("/") then
		wanted[simple(header:match("^[^/]+"))] = true
	end
	for _, path in ipairs(paths) do
		local owner = output({ "pacman", "-Qqo", path })
		if owner and not owner:match("\n") then
			if owner == "glibc" or owner == "linux-api-headers" or owner == "gcc" then
				return {}
			end
			local pcs, libs = {}, {}
			for _, file in ipairs(lines({ "pacman", "-Qlq", owner })) do
				local pc = file:match("^/usr/[%w]+/pkgconfig/(.+)%.pc$")
				local lib = file:match("^/usr/lib/lib([^/]+)%.so$")
				table.insert(pc and pcs or libs, pc or lib)
			end
			local function choose(names)
				local best = vim.tbl_filter(function(n)
					return wanted[simple(n)]
				end, names)
				return #best > 0 and { best[1] } or #names == 1 and names or nil
			end
			local pc = choose(pcs)
			if pc and pc_exists(pc[1]) then
				return pc
			end
			local lib = choose(libs)
			local include = path:sub(1, -(#header + 2))
			return { flags = (include ~= "/usr/include" and "-I" .. include or "") .. (lib and " -l" .. lib[1] or "") }
		end
	end
	return {}
end

local function gtk(header, text)
	local old = text:match("gtk_main%s*%(")
		or text:match("gtk_container_add")
		or text:match("gtk_widget_show_all")
		or text:match("gtk_init%s*%(%s*&")
		or text:match("Gtk::Main")
		or text:match("show_all")
	local names = header:match("^gtkmm") and { "gtkmm-4.0", "gtkmm-3.0" } or { "gtk4", "gtk+-3.0" }
	if old then
		names = { names[2], names[1] }
	end
	return pc_exists(names[1]) and names[1] or pc_exists(names[2]) and names[2] or nil
end

--- Everything the compiler needs for these sources:
---   cflags, libs   text for the command line
---   extra          more source files that belong to the program
---   before         list of commands to run first (Qt code generators), or nil
---   missing        { "SFML/Graphics.hpp" = "sfml", ... } not on this computer
function M.cpp(sources, c)
	local include_dirs, cflags = {}, {}
	for _, dir in ipairs({
		c.root .. "/include",
		c.dir .. "/include",
		vim.fs.dirname(c.dir) .. "/include",
		c.root .. "/src",
		c.root,
	}) do
		if dir ~= "/usr/include" and exists(dir) and not vim.list_contains(include_dirs, dir) then
			table.insert(include_dirs, dir)
		end
	end
	local system, headers, extra = scan(sources, include_dirs)
	for _, dir in ipairs(#headers > 0 and include_dirs or {}) do
		table.insert(cflags, "-I" .. q(dir))
	end

	local text = table.concat(vim.tbl_map(util.read, sources), "\n")
	local pcs, order, libs, missing, qt = {}, {}, {}, {}, nil
	local function use(name)
		if name and not pcs[name] then
			pcs[name] = true
			table.insert(order, name)
		end
	end

	local own_ui = function(header)
		return header:match("^ui_.+%.h$") or header:match("%.moc$") or header:match("^moc_")
	end
	for header in vim.spairs(system) do
		if header == "omp.h" then
			table.insert(cflags, "-fopenmp")
		elseif header:match("^wx/") and util.has("wx-config") then
			libs.wx = "$(wx-config --cxxflags --libs)"
		elseif header:match("^gtk/gtk%.h$") or header:match("^gtkmm") then
			local name = gtk(header, text)
			use(name)
			missing[header] = not name and "gtk4" or nil
		elseif not own_ui(header) and not is_standard(header) then
			local module = cached("qt:" .. header, function()
				return qt_module(header)
			end)
			local found = module and { module }
			if module then
				qt = qt or module:match("^Qt%d")
			end
			for _, rule in ipairs(found and {} or special) do
				if header:match(rule[1]) and pc_exists(rule[2][1]) then
					found = rule[2]
					break
				end
			end
			found = found or cached("lib:" .. header, function()
				return library_of(header)
			end)
			if found then
				for _, name in ipairs(found) do
					use(name)
				end
				if found.flags then
					libs[found.flags] = found.flags
				end
				local boost = header:match("^boost/([%w_]+)")
				if boost and exists("/usr/lib/libboost_" .. boost .. ".so") then
					libs[boost] = "-lboost_" .. boost
				end
			else
				local package = ""
				for _, p in ipairs(packages) do
					if header:match(p[1]) then
						package = p[2]
						break
					end
				end
				missing[header] = package
			end
		end
	end

	local before = {}
	if qt then
		use(qt .. "Core")
		local tools = qt == "Qt6" and output({ "pkg-config", "--variable=libexecdir", "Qt6Core" })
			or output({ "pkg-config", "--variable=host_bins", "Qt5Core" })
		local gen = util.output_path(sources[1], "qt-generated")
		local all = vim.list_extend(vim.list_extend({}, sources), extra)
		local function step(tool, file, out)
			table.insert(before, string.format("%s/%s %s -o %s/%s", tools, tool, q(file), q(gen), q(out)))
		end
		for _, file in ipairs(headers) do
			local code = strip_comments(util.read(file))
			if code:match("%f[%w_]Q_OBJECT%f[^%w_]") or code:match("%f[%w_]Q_GADGET%f[^%w_]") then
				local out = "moc_" .. vim.fn.fnamemodify(file, ":t:r") .. ".cpp"
				step("moc", file, out)
				table.insert(extra, gen .. "/" .. out)
			end
		end
		for _, file in ipairs(all) do
			local stem = vim.fn.fnamemodify(file, ":t:r")
			if util.read(file):match('#%s*include%s*"' .. vim.pesc(stem) .. '%.moc"') then
				step("moc", file, stem .. ".moc")
			end
		end
		for _, file in ipairs(glob(esc(c.dir) .. "/*.ui")) do
			step("uic", file, "ui_" .. vim.fn.fnamemodify(file, ":t:r") .. ".h")
			use(qt .. "Widgets")
		end
		for _, file in ipairs(glob(esc(c.dir) .. "/*.qrc")) do
			local stem = vim.fn.fnamemodify(file, ":t:r")
			table.insert(
				before,
				string.format(
					"%s/rcc -name %s %s -o %s/%s",
					tools,
					q(stem),
					q(file),
					q(gen),
					q("qrc_" .. stem .. ".cpp")
				)
			)
			table.insert(extra, gen .. "/qrc_" .. stem .. ".cpp")
		end
		if #before > 0 then
			table.insert(before, 1, "mkdir -p " .. q(gen))
		end
		vim.list_extend(cflags, { "-fPIC", "-I" .. q(gen), "-I" .. q(c.dir) })
	end

	local link = vim.tbl_values(libs)
	local once = {}
	cflags = vim.tbl_filter(function(flag)
		local new = not once[flag]
		once[flag] = true
		return new
	end, cflags)
	local own_flags, plain = table.concat(cflags, " "), ""
	if #order > 0 then
		local function pkg(what)
			return cached(what .. table.concat(order, " "), function()
				return output(vim.list_extend({ "pkg-config", what }, vim.deepcopy(order)))
			end) or ""
		end
		plain = pkg("--cflags")
		table.insert(cflags, "$(pkg-config --cflags " .. table.concat(order, " ") .. ")")
		table.insert(link, "$(pkg-config --libs " .. table.concat(order, " ") .. ")")
	end
	return {
		cflags = table.concat(cflags, " "),
		libs = table.concat(link, " "),
		extra = extra,
		-- the same flags as plain words, for clangd
		plain_cflags = vim.split(own_flags:gsub("'", "") .. " " .. plain, "%s+", { trimempty = true }),
		before = #before > 0 and before or nil,
		missing = missing,
	}
end

--- Tell clangd the same flags, so the editor does not mark the includes as
--- errors. Projects with their own compile_commands.json are left alone.
local sent = {}
function M.teach_clangd(buf, resolve)
	local file = vim.api.nvim_buf_get_name(buf)
	local ft = vim.bo[buf].filetype
	local client = vim.lsp.get_clients({ bufnr = buf, name = "clangd" })[1]
	if not client or file == "" or not (ft == "c" or ft == "cpp") then
		return
	end
	local own = { "compile_commands.json", "build/compile_commands.json", "compile_flags.txt", ".clangd" }
	for _, name in ipairs(own) do
		if vim.fs.root(file, name) then
			return
		end
	end
	local command = resolve(file, ft)
	local key = client.id .. file
	if not command or vim.deep_equal(sent[key], command) then
		return
	end
	sent[key] = command
	client:notify("workspace/didChangeConfiguration", {
		settings = {
			compilationDatabaseChanges = {
				[file] = { workingDirectory = vim.fs.dirname(file), compilationCommand = command },
			},
		},
	})
end

-- ---- Java ------------------------------------------------------------------------------

local function java_home()
	return "/usr/lib/jvm/default"
end

--- { cp = "a.jar:b.jar", flags = "--module-path ...", missing = "java-openjfx", junit = jar }
function M.java(file, root)
	local text = util.read(file)
	local jars = {}
	for _, dir in ipairs({ root, root .. "/lib", root .. "/libs" }) do
		vim.list_extend(jars, glob(esc(dir) .. "/*.jar"))
	end
	-- jars added in Eclipse
	for path in util.read(root .. "/.classpath"):gmatch('kind="lib"[^>]-path="([^"]+%.jar)"') do
		path = path:sub(1, 1) == "/" and path or root .. "/" .. path
		if exists(path) and not vim.list_contains(jars, path) then
			table.insert(jars, path)
		end
	end
	local r = { flags = "" }
	if text:match("import%s+javafx%.") then
		local fx = glob("/usr/lib/jvm/java-*-openjfx/lib")
		table.insert(fx, exists("/usr/share/openjfx/lib") and "/usr/share/openjfx/lib" or nil)
		if #fx > 0 then
			r.flags = "--module-path "
				.. q(fx[#fx])
				.. " --add-modules javafx.controls,javafx.fxml,javafx.media,javafx.swing"
		elseif not exists(java_home() .. "/jmods/javafx.controls.jmod") then
			r.missing = "java-openjfx"
		end
	end
	if text:match("import%s+static%s+org%.junit") or text:match("import%s+org%.junit") then
		vim.list_extend(jars, glob(vim.fn.stdpath("data") .. "/junit/*.jar"))
		r.junit = glob(vim.fn.stdpath("data") .. "/junit/junit-platform-console-standalone*.jar")[1]
	end
	-- classes built by Eclipse, for those whose source is missing
	if exists(root .. "/bin/") then
		table.insert(jars, root .. "/bin")
	end
	r.cp = table.concat(jars, ":")
	return r
end

-- ---- Imports that are not installed: { label, cmd } that installs them ----------------------

local pip_names = {
	cv2 = "opencv-python",
	PIL = "pillow",
	sklearn = "scikit-learn",
	skimage = "scikit-image",
	yaml = "pyyaml",
	bs4 = "beautifulsoup4",
	dotenv = "python-dotenv",
	serial = "pyserial",
	dateutil = "python-dateutil",
	jwt = "pyjwt",
	OpenGL = "PyOpenGL",
	telegram = "python-telegram-bot",
	discord = "discord.py",
	docx = "python-docx",
	pptx = "python-pptx",
	fitz = "pymupdf",
	Crypto = "pycryptodome",
	usb = "pyusb",
	git = "gitpython",
	magic = "python-magic",
	win32api = "pywin32",
	rest_framework = "djangorestframework",
	flask_sqlalchemy = "flask-sqlalchemy",
	flask_cors = "flask-cors",
	psycopg2 = "psycopg2-binary",
	MySQLdb = "mysqlclient",
	attr = "attrs",
	customtkinter = "customtkinter",
}

-- Only unconditional imports count; one inside try: is optional
local py_scan = [[
import ast, importlib.util, sys
file, root = sys.argv[1:3]
sys.path[:0] = [file.rsplit("/", 1)[0], root, root + "/src"]
try:
    tree = ast.parse(open(file, encoding="utf-8").read())
except Exception:
    sys.exit()
names = sys.argv[3:]
for n in tree.body:
    if isinstance(n, ast.Import):
        names += [a.name for a in n.names]
    elif isinstance(n, ast.ImportFrom) and n.level == 0:
        names.append(n.module)
for n in dict.fromkeys(x.split(".")[0] for x in names):
    if n in sys.builtin_module_names or n == "__main__":
        continue
    try:
        found = importlib.util.find_spec(n)
    except Exception:
        found = True
    if not found:
        print(n)
]]

local js_scan = [[
const [file] = process.argv.slice(1), fs = require("fs"), m = require("module");
const text = fs.readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "").replace(/^\s*\/\/.*$/gm, "");
const found = new Set(), re = /^\s*(?:import|export)\s[^;'"]*?from\s*['"]([^'"]+)['"]|^\s*import\s*['"]([^'"]+)['"]|\brequire\(\s*['"]([^'"]+)['"]\s*\)/gm;
for (const x of text.matchAll(re)) found.add(x[1] || x[2] || x[3]);
for (const s of found) {
  if (/^[.\/#@~]\/|^[.\/#]|^\w+:/.test(s) || m.isBuiltin(s)) continue;
  const name = s.split("/").slice(0, s[0] === "@" ? 2 : 1).join("/");
  if (!/^(@[\w.-]+\/)?[\w.-]+$/.test(name)) continue;
  let dir = require("path").dirname(file), ok = false;
  for (;;) { if (fs.existsSync(dir + "/node_modules/" + name)) { ok = true; break; } const up = require("path").dirname(dir); if (up === dir) break; dir = up; }
  if (!ok) console.log(name);
}
]]

--- c: file context; python: the interpreter F5 would use; more: extra Python modules
function M.missing(c, python, more)
	if c.ft == "python" then
		local names = lines(vim.list_extend({ python, "-c", py_scan, c.file, c.root }, more or {}))
		if #names == 0 then
			return nil
		end
		local packages_ = vim.tbl_map(function(n)
			return q(pip_names[n] or n)
		end, names)
		-- a virtual environment outside of the project; the system's packages stay visible
		local venv = python:match("^(.*)/bin/python$")
		local own = util.venv(c.root)
		local prepare = venv and "" or "python3 -m venv --system-site-packages " .. q(own) .. " && "
		local pip = venv and q(python) or q(own .. "/bin/python")
		return {
			names = names,
			label = "pip install " .. table.concat(packages_, " "):gsub("'", ""),
			cmd = prepare .. pip .. " -m pip install " .. table.concat(packages_, " "),
			cwd = c.root,
		}
	elseif c.ft:match("^javascript") or c.ft:match("^typescript") then
		if not util.has("node") then
			return nil
		end
		local names = lines({ "node", "-e", js_scan, c.file })
		if #names == 0 then
			return nil
		end
		local project = vim.fs.root(c.file, "package.json")
		local pm = project
				and (exists(project .. "/pnpm-lock.yaml") and "pnpm add" or exists(project .. "/yarn.lock") and "yarn add" or (exists(
					project .. "/bun.lock"
				) and "bun add"))
			or "npm install"
		local cmd = pm .. " " .. table.concat(vim.tbl_map(q, names), " ")
		return { names = names, label = cmd:gsub("'", ""), cmd = cmd, cwd = project or c.root }
	elseif c.ft == "go" then
		local module = vim.fs.root(c.file, "go.mod")
		local mod = module and util.read(module .. "/go.mod") or ""
		local own = mod:match("module%s+(%S+)")
		local names = {}
		for path in util.read(c.file):gmatch('\n%s*[%w_%.]*%s*"([%w%-]+%.[%w%-%.]+/[^"\n]+)"') do
			local known = own and vim.startswith(path, own)
			for required in mod:gmatch("([%w%-%.]+%.[%w%-%.]+/%S+)%s+v") do
				known = known or vim.startswith(path, required)
			end
			if not known then
				table.insert(names, path)
			end
		end
		if #names == 0 then
			return nil
		end
		local init = module and "" or "go mod init " .. q((vim.fs.basename(c.dir):gsub("[^%w_-]", "-"))) .. " && "
		return {
			names = names,
			label = init:gsub("'", "") .. "go mod tidy",
			cmd = init .. "go mod tidy",
			cwd = module or c.dir,
		}
	end
end

return M
