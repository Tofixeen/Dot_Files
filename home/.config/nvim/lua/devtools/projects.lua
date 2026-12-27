-- lua/devtools/projects.lua — finds what a PROJECT can run
--
-- Every detector looks at one folder and adds targets:
--   name   shown in the menu
--   cmd    shell command, started in `cwd` (that folder)
--   main   true = this starts the app (F5 offers it); false = build, test, ...
--   build  optional command to run before cmd / before debugging
--   debug  optional function that returns a debugger configuration for F6
-- To support a new framework, add a detector to the list below. Without one,
-- F7 → "Type a command" does the same for a single project.

local util = require("devtools.util")
local langs = require("devtools.langs")
local q, has, exists = util.q, util.has, util.exists

local M = {}
local detectors = {}

local function detector(fn)
	table.insert(detectors, fn)
end

local function first(dir, names)
	for _, name in ipairs(names) do
		if exists(dir .. "/" .. name) then
			return dir .. "/" .. name
		end
	end
end

-- ---- package.json: React, Next, Vue, Svelte, Angular, Express, Nest, ... -----
detector(function(dir, add)
	local pkg = util.read_json(dir .. "/package.json")
	if not pkg then
		return
	end
	-- a workspace keeps its lock file in a parent folder
	local function lock(name)
		return vim.fs.find(name, { path = dir, upward = true, stop = vim.env.HOME })[1]
	end
	local pm = (pkg.packageManager or ""):match("^%a+")
		or lock("pnpm-lock.yaml") and "pnpm"
		or lock("yarn.lock") and "yarn"
		or (lock("bun.lock") or lock("bun.lockb")) and "bun"
		or "npm"

	local has_deps = next(pkg.dependencies or {}) or next(pkg.devDependencies or {})
	if has_deps and not vim.fs.find("node_modules", { path = dir, upward = true, stop = vim.env.HOME })[1] then
		add({ name = pm .. " install   (packages are missing)", cmd = pm .. " install", once = true, main = true })
	end

	local starts = { dev = 1, start = 2, serve = 3, ["start:dev"] = 4, develop = 5, preview = 6 }
	local names = vim.tbl_keys(pkg.scripts or {})
	table.sort(names, function(a, b)
		local x, y = starts[a] or 99, starts[b] or 99
		if x ~= y then
			return x < y
		end
		return a < b
	end)
	for _, name in ipairs(names) do
		add({
			name = pm .. " run " .. name,
			cmd = pm .. " run " .. q(name),
			main = starts[name] ~= nil,
			debug = function()
				return {
					type = "pwa-node",
					request = "launch",
					runtimeExecutable = pm,
					runtimeArgs = { "run", name },
					console = "integratedTerminal",
				}
			end,
		})
	end
end)

detector(function(dir, add)
	local conf = util.read_json(dir .. "/deno.json") or util.read_json(dir .. "/deno.jsonc")
	for name in vim.spairs(conf and conf.tasks or {}) do
		add({ name = "deno task " .. name, cmd = "deno task " .. q(name), main = name == "dev" or name == "start" })
	end
end)

-- ---- Python: Django, FastAPI, Flask, Streamlit, ... ----------------------------
local function python_module(name, args, extra)
	return function()
		return vim.tbl_extend("force", {
			type = "python",
			request = "launch",
			module = name,
			args = args,
			console = "integratedTerminal",
			justMyCode = false,
		}, extra or {})
	end
end

detector(function(dir, add, c)
	local py = q(langs.python(dir))
	if exists(dir .. "/manage.py") then
		local function django(...)
			local args = { ... }
			return function()
				return {
					type = "python",
					request = "launch",
					program = dir .. "/manage.py",
					args = args,
					django = true,
					console = "integratedTerminal",
					justMyCode = false,
				}
			end
		end
		add({
			name = "Django: runserver",
			cmd = py .. " manage.py runserver",
			main = true,
			modules = { "django" },
			debug = django("runserver", "--noreload"),
		})
		add({ name = "Django: migrate", cmd = py .. " manage.py migrate" })
		add({ name = "Django: makemigrations", cmd = py .. " manage.py makemigrations" })
		add({ name = "Django: test", cmd = py .. " manage.py test", debug = django("test") })
		add({ name = "Django: shell", cmd = py .. " manage.py shell" })
	end

	-- The app object can be in the open file or in one of the usual files
	local seen = {}
	local usual =
		{ "main.py", "app.py", "app/main.py", "src/main.py", "wsgi.py", "api.py", "server.py", "streamlit_app.py" }
	local files = vim.tbl_map(function(name)
		return dir .. "/" .. name
	end, usual)
	if c.file and c.file:match("%.py$") and vim.startswith(c.file, dir .. "/") then
		table.insert(files, 1, c.file)
	end
	for _, file in ipairs(files) do
		if not seen[file] and exists(file) then
			seen[file] = true
			local text = util.read(file)
			local rel = file:sub(#dir + 2)
			local mod = rel:gsub("%.py$", ""):gsub("/", ".")
			local fastapi = text:match("\n([%w_]+)%s*[:%w%s]*=%s*FastAPI%(") or text:match("^([%w_]+)%s*=%s*FastAPI%(")
			local flask = text:match("\n([%w_]+)%s*[:%w%s]*=%s*Flask%(")
			if fastapi then
				local app = mod .. ":" .. fastapi
				add({
					name = "FastAPI: " .. app,
					cmd = py .. " -m uvicorn " .. q(app) .. " --reload",
					main = true,
					modules = { "fastapi", "uvicorn" },
					debug = python_module("uvicorn", { app }),
				})
			end
			if flask or text:match("\ndef create_app%(") then
				add({
					name = "Flask: " .. mod,
					cmd = py .. " -m flask --app " .. q(mod) .. " run --debug",
					main = true,
					modules = { "flask" },
					debug = python_module("flask", { "--app", mod, "run", "--no-reload" }, { jinja = true }),
				})
			end
			for name, args in pairs({ streamlit = "run", gradio = false, nicegui = false }) do
				if text:match("%f[%w]import%s+" .. name) or text:match("%f[%w]from%s+" .. name) then
					add({
						name = name .. ": " .. rel,
						cmd = args and (py .. " -m " .. name .. " " .. args .. " " .. q(rel)) or (py .. " " .. q(rel)),
						main = true,
						modules = { name },
						debug = args and python_module(name, { args, rel }) or nil,
					})
				end
			end
		end
	end

	if first(dir, { "scrapy.cfg" }) then
		add({ name = "Scrapy: list spiders", cmd = py .. " -m scrapy list", main = true })
	end
	if
		first(dir, { "pytest.ini", "conftest.py", "tests", "tox.ini" })
		and first(dir, { "pyproject.toml", "setup.py", "requirements.txt", "pytest.ini", "conftest.py" })
	then
		add({ name = "pytest", cmd = py .. " -m pytest", debug = python_module("pytest", {}) })
	end
	if exists(dir .. "/requirements.txt") and not first(dir, { ".venv", "venv" }) then
		add({
			name = "Install requirements.txt",
			cmd = "python3 -m venv --system-site-packages " .. q(util.venv(dir)) .. " && " .. q(
				util.venv(dir) .. "/bin/pip"
			) .. " install -r requirements.txt",
			once = true,
		})
	end
	if exists(dir .. "/uv.lock") then
		add({ name = "uv sync", cmd = "uv sync", once = true })
	end
end)

-- ---- Rust, Go -------------------------------------------------------------------
detector(function(dir, add)
	if not exists(dir .. "/Cargo.toml") then
		return
	end
	local text = util.read(dir .. "/Cargo.toml")
	if text:match("\ntauri%s*=") or exists(dir .. "/tauri.conf.json") then
		add({ name = "Tauri: dev", cmd = "cargo tauri dev", main = true })
	elseif text:match("\ndioxus%s*=") then
		add({ name = "Dioxus: serve", cmd = "dx serve", main = true })
	elseif text:match("\nleptos%s*=") then
		add({ name = "Leptos: watch", cmd = "cargo leptos watch", main = true })
	end
	add({ name = "cargo run", cmd = "cargo run" })
	add({ name = "cargo run --release", cmd = "cargo run --release" })
	add({ name = "cargo test", cmd = "cargo test" })
	add({ name = "cargo clippy", cmd = "cargo clippy" })
end)

detector(function(dir, add)
	if not exists(dir .. "/go.mod") then
		return
	end
	if first(dir, { "wails.json" }) then
		add({ name = "Wails: dev", cmd = "wails dev", main = true })
	end
	local function go(name, path)
		add({
			name = "go run " .. name,
			cmd = "go run " .. q(name),
			main = name ~= ".",
			debug = function()
				return { type = "go", request = "launch", mode = "debug", program = path }
			end,
		})
	end
	if exists(dir .. "/main.go") then
		go(".", dir)
	end
	for _, path in ipairs(vim.fn.glob(vim.fn.escape(dir, "[]*?{}\\") .. "/cmd/*/", false, true)) do
		path = path:gsub("/$", "")
		go("./cmd/" .. vim.fs.basename(path), path)
	end
	add({ name = "go test ./...", cmd = "go test ./..." })
	add({ name = "go mod tidy", cmd = "go mod tidy" })
end)

-- ---- .NET: console, ASP.NET, Blazor, MAUI -----------------------------------------
detector(function(dir, add)
	for name in vim.fs.dir(dir) do
		if name:match("%.[cf]sproj$") then
			local web = util.read(dir .. "/" .. name):match("Microsoft%.NET%.Sdk%.[%w%.]*Web") ~= nil
			local function debug()
				return { type = "coreclr", request = "launch", project = dir .. "/" .. name }
			end
			local run = "dotnet run --project " .. q(name)
			add({
				name = "dotnet run (" .. name .. ")",
				cmd = run,
				main = web,
				build = "dotnet build " .. q(name),
				debug = debug,
				build_only_debug = true,
			})
			add({ name = "dotnet watch (" .. name .. ")", cmd = "dotnet watch --project " .. q(name), main = web })
			add({ name = "dotnet test (" .. name .. ")", cmd = "dotnet test " .. q(name) })
		end
	end
end)

-- ---- Java, Kotlin, Android: Maven and Gradle ----------------------------------------
detector(function(dir, add)
	if exists(dir .. "/pom.xml") then
		local mvn = exists(dir .. "/mvnw") and "sh ./mvnw" or "mvn"
		local text = util.read(dir .. "/pom.xml")
		if text:match("spring%-boot") then
			add({ name = "Spring Boot: run (Maven)", cmd = mvn .. " spring-boot:run", main = true })
		elseif text:match("quarkus") then
			add({ name = "Quarkus: dev (Maven)", cmd = mvn .. " quarkus:dev", main = true })
		elseif text:match("javafx%-maven") then
			add({ name = "JavaFX: run (Maven)", cmd = mvn .. " javafx:run", main = true })
		elseif text:match("exec%-maven") or text:match("<mainClass>") then
			add({
				name = "Run main class (Maven)",
				cmd = mvn .. " -q compile exec:java",
				main = true,
				debug_java = true,
			})
		end
		add({ name = "mvn package", cmd = mvn .. " package" })
		add({ name = "mvn test", cmd = mvn .. " test" })
	end
	local gradle_file = first(dir, { "build.gradle", "build.gradle.kts" })
	if gradle_file or first(dir, { "settings.gradle", "settings.gradle.kts" }) then
		local gradle = exists(dir .. "/gradlew") and "sh ./gradlew" or "gradle"
		local text = gradle_file and util.read(gradle_file) or ""
		if text:match("springframework%.boot") then
			add({ name = "Spring Boot: run (Gradle)", cmd = gradle .. " bootRun", main = true })
		elseif text:match("com%.android%.application") then
			add({ name = "Android: install on device", cmd = gradle .. " installDebug", main = true })
		elseif text:match("application") then
			add({ name = "gradle run", cmd = gradle .. " run --console=plain", main = true })
		end
		add({ name = "gradle build", cmd = gradle .. " build" })
		add({ name = "gradle test", cmd = gradle .. " test" })
	end
end)

-- ---- C and C++: CMake, Meson, PlatformIO, Arduino ---------------------------------------
detector(function(dir, add)
	if exists(dir .. "/CMakeLists.txt") then
		local text = util.read(dir .. "/CMakeLists.txt"):gsub("#[^\n]*", "")
		local project = text:match("project%s*%(%s*([%w_%-%.]+)") or ""
		local out = util.output_path(dir, "cmake-build") -- nothing is written into the project
		local build = "cmake -S . -B " .. q(out) .. " -DCMAKE_BUILD_TYPE=Debug && cmake --build " .. q(out) .. " -j"
		for name in text:gmatch("add_executable%s*%(%s*([^%s%)]+)") do
			name = name:gsub("%${PROJECT_NAME}", project):gsub("%${CMAKE_PROJECT_NAME}", project)
			if not name:match("[%${}]") then
				add({
					name = "CMake: " .. name,
					build = build,
					cmd = '"$(find ' .. q(out) .. " -type f -perm -u+x -name " .. q(name) .. ' | head -n 1)"',
					main = true,
					debug = function()
						local found = vim.fs.find(name, { path = out, type = "file" })[1]
						return { type = "codelldb", request = "launch", program = found or (out .. "/" .. name) }
					end,
				})
			end
		end
		add({ name = "CMake: build", cmd = build })
		add({ name = "CMake: tests", build = build, cmd = "ctest --output-on-failure --test-dir " .. q(out) })
	end
	if exists(dir .. "/meson.build") then
		local text = util.read(dir .. "/meson.build")
		local out = util.output_path(dir, "meson-build")
		local build = string.format(
			"{ [ -d %s ] || meson setup %s --buildtype=debug; } && meson compile -C %s",
			q(out),
			q(out),
			q(out)
		)
		for name in text:gmatch("executable%s*%(%s*['\"]([^'\"]+)['\"]") do
			add({
				name = "Meson: " .. name,
				build = build,
				cmd = q(out .. "/" .. name),
				main = true,
				debug = function()
					return { type = "codelldb", request = "launch", program = out .. "/" .. name }
				end,
			})
		end
		add({ name = "Meson: build", cmd = build })
	end
	for name in vim.fs.dir(dir) do
		if name:match("%.pro$") and util.has("qmake6") then
			local out = util.output_path(dir .. "/" .. name, "qmake-build")
			local target = util.read(dir .. "/" .. name):match("TARGET%s*=%s*(%S+)") or name:gsub("%.pro$", "")
			add({
				name = "Qt: " .. name,
				build = string.format(
					"mkdir -p %s && cd %s && qmake6 CONFIG+=debug %s && make -j4",
					q(out),
					q(out),
					q(dir .. "/" .. name)
				),
				cmd = q(out .. "/" .. target),
				main = true,
				debug = function()
					return { type = "codelldb", request = "launch", program = out .. "/" .. target }
				end,
			})
		end
	end
	if exists(dir .. "/platformio.ini") then
		add({ name = "PlatformIO: upload and monitor", cmd = "pio run -t upload -t monitor", main = true })
		add({ name = "PlatformIO: build", cmd = "pio run" })
	end
end)

-- ---- One marker file, a few fixed commands -----------------------------------------------
-- { files, { name, command, main } ... }; contents = text the file must contain
local simple = {
	{
		{ "artisan" },
		{ "Laravel: serve", "php artisan serve", true },
		{ "Laravel: migrate", "php artisan migrate" },
		{ "Laravel: test", "php artisan test" },
	},
	{ { "bin/console" }, { "Symfony: serve", "symfony server:start || php -S localhost:8000 -t public", true } },
	{
		{ "bin/rails" },
		{ "Rails: server", "bin/rails server", true },
		{ "Rails: migrate", "bin/rails db:migrate" },
		{ "Rails: test", "bin/rails test" },
		{ "Rails: console", "bin/rails console" },
	},
	{ { "config.ru" }, { "Rack: rackup", "bundle exec rackup", true } },
	{ { "_config.yml" }, contents = "jekyll", { "Jekyll: serve", "bundle exec jekyll serve", true } },
	{ { "mix.exs" }, contents = "phoenix", { "Phoenix: server", "mix phx.server", true } },
	{ { "mix.exs" }, { "mix run", "mix run", true }, { "mix test", "mix test" }, { "iex -S mix", "iex -S mix" } },
	{
		{ "pubspec.yaml" },
		contents = "flutter:",
		{ "Flutter: run", "flutter run", true },
		{ "Flutter: test", "flutter test" },
	},
	{ { "gleam.toml" }, { "gleam run", "gleam run", true }, { "gleam test", "gleam test" } },
	{ { "stack.yaml" }, { "stack run", "stack run", true }, { "stack test", "stack test" } },
	{ { "cabal.project" }, { "cabal run", "cabal run", true }, { "cabal test", "cabal test" } },
	{ { "dune-project" }, { "dune build", "dune build", true }, { "dune test", "dune test" } },
	{ { "build.sbt" }, { "sbt run", "sbt run", true }, { "sbt test", "sbt test" } },
	{ { "deps.edn" }, { "clojure -M:run", "clojure -M:run", true } },
	{ { "project.clj" }, { "lein run", "lein run", true } },
	{ { "Package.swift" }, { "swift run", "swift run", true }, { "swift test", "swift test" } },
	{ { "build.zig" }, { "zig build run", "zig build run", true }, { "zig build test", "zig build test" } },
	{ { "shard.yml" }, { "shards run", "shards run", true } },
	{ { "dub.json", "dub.sdl" }, { "dub run", "dub run", true } },
	{ { "v.mod" }, { "v run .", "v run .", true } },
	{ { "project.godot" }, { "Godot: run", "godot --path .", true }, { "Godot: editor", "godot -e --path ." } },
	{ { "main.lua" }, contents = "love%.", { "LÖVE: run", "love .", true } },
	{ { "hugo.toml", "hugo.yaml" }, { "Hugo: server", "hugo server -D", true } },
	{ { "mkdocs.yml" }, { "MkDocs: serve", "mkdocs serve", true } },
	{ { "foundry.toml" }, { "forge build", "forge build", true }, { "forge test", "forge test" } },
	{ { "app.R", "server.R" }, { "Shiny: run", "Rscript -e 'shiny::runApp(launch.browser = TRUE)'", true } },
	{ { "main.tf" }, { "terraform plan", "terraform plan", true }, { "terraform validate", "terraform validate" } },
	{
		{ "docker-compose.yml", "docker-compose.yaml", "compose.yml", "compose.yaml" },
		{ "docker compose up", "docker compose up --build", true },
		{ "docker compose down", "docker compose down" },
	},
	{
		{ "Dockerfile" },
		{ "docker build and run", 'docker build -t "devtools-run" . && docker run --rm -it -P devtools-run' },
	},
}

detector(function(dir, add)
	for _, entry in ipairs(simple) do
		local file = first(dir, entry[1])
		if file and (not entry.contents or util.read(file):match(entry.contents)) then
			for i = 2, #entry do
				add({ name = entry[i][1], cmd = entry[i][2], main = entry[i][3] })
			end
		end
	end
end)

-- ---- Task files: make, just, task ----------------------------------------------------------
detector(function(dir, add)
	local makefile = first(dir, { "GNUmakefile", "Makefile", "makefile" })
	if makefile then
		local seen = {}
		add({ name = "make", cmd = "make" })
		for line in util.read(makefile):gmatch("[^\n]+") do
			local name = line:match("^([%w][%w_%-]*)%s*:%f[^:]")
			if name and not line:match("^[%w_%-]+%s*:=") and not seen[name] then
				seen[name] = true
				add({ name = "make " .. name, cmd = "make " .. q(name), main = name == "run" or name == "dev" })
			end
		end
	end
	local just = first(dir, { "justfile", "Justfile", ".justfile" })
	if just then
		for line in util.read(just):gmatch("[^\n]+") do
			local name = not line:match(":=") and line:match("^@?([%w][%w_%-]*)[^:]*:")
			if name and name ~= "set" and name ~= "alias" and name ~= "export" then
				add({ name = "just " .. name, cmd = "just " .. q(name), main = name == "run" or name == "dev" })
			end
		end
	end
	local task = first(dir, { "Taskfile.yml", "Taskfile.yaml" })
	if task then
		local tasks = util.read(task):match("\ntasks:%s*\n(.*)") or ""
		for name in ("\n" .. tasks):gmatch("\n  ([%w][%w_:%-]*):") do
			add({ name = "task " .. name, cmd = "task " .. q(name), main = name == "run" or name == "dev" })
		end
	end
end)

-- ---- VS Code files: tasks.json and launch.json ------------------------------------------------
detector(function(dir, add, c)
	local function fill(value)
		if type(value) == "table" then
			return vim.tbl_map(fill, value)
		elseif type(value) ~= "string" then
			return value
		end
		local file = c.file or ""
		local vars = {
			workspaceFolder = dir,
			workspaceRoot = dir,
			workspaceFolderBasename = vim.fs.basename(dir),
			cwd = dir,
			file = file,
			fileDirname = vim.fs.dirname(file),
			fileBasename = vim.fs.basename(file),
			fileBasenameNoExtension = vim.fn.fnamemodify(file, ":t:r"),
			relativeFile = file:sub(#dir + 2),
		}
		return (
			value:gsub("%${([%w:_]+)}", function(name)
				return vars[name] or name:match("^env:") and (vim.env[name:sub(5)] or "") or nil
			end)
		)
	end

	local tasks = util.read_json(dir .. "/.vscode/tasks.json")
	for _, t in ipairs(tasks and tasks.tasks or {}) do
		local command = t.command or (t.script and "npm run " .. t.script)
		if type(command) == "string" then
			local cmd = fill(command)
			for _, arg in ipairs(t.args or {}) do
				cmd = cmd .. " " .. q(fill(type(arg) == "table" and arg.value or arg))
			end
			add({
				name = "Task: " .. (t.label or command),
				cmd = cmd,
				main = true,
				cwd = t.options and fill(t.options.cwd),
			})
		end
	end

	if exists(dir .. "/.vscode/launch.json") then
		local ok, configs = pcall(function()
			local vscode = require("dap.ext.vscode")
			vscode.json_decode = util.decode
			return vscode.getconfigs(dir .. "/.vscode/launch.json")
		end)
		if not ok then
			util.err("launch.json: " .. tostring(configs))
			return
		end
		for _, config in ipairs(configs) do
			add({
				name = "Debug: " .. (config.name or config.type),
				main = true,
				debug = function()
					local mt = getmetatable(config)
					local plain = mt and mt.__call and config() or config
					return fill(setmetatable(vim.deepcopy(plain), nil))
				end,
			})
		end
	end
end)

--- Folders to look at: from the file up to the git root. Without git, only up
--- to the nearest folder that has something to run.
local function folders(dir)
	local git = vim.fs.root(dir, ".git")
	local home = vim.fs.normalize(vim.env.HOME)
	local list = {}
	for _ = 1, 12 do
		if dir == home or dir == "/" or dir == "/tmp" then
			break
		end
		table.insert(list, dir)
		if dir == git then
			break
		end
		dir = vim.fs.dirname(dir)
	end
	return list, git
end

--- Returns the targets and the project folder (key for the remembered choice)
function M.find(c)
	local targets, names, root = {}, {}, nil
	local list, git = folders(c.dir)
	for _, dir in ipairs(list) do
		local before = #targets
		for _, detect in ipairs(detectors) do
			local ok, err = pcall(detect, dir, function(t)
				t.cwd = t.cwd or dir
				if names[t.name] then
					t.name = t.name .. "  [" .. vim.fs.basename(dir) .. "]"
				end
				if not names[t.name] then
					names[t.name] = true
					table.insert(targets, t)
				end
			end, c)
			if not ok then
				util.err("Project detection: " .. tostring(err))
			end
		end
		if #targets > before then
			root = dir
			if not git then
				break
			end
		end
	end
	root = git or root or c.root
	-- the ones that start the app come first
	local sorted = {}
	for _, want in ipairs({ true, false }) do
		for _, t in ipairs(targets) do
			if (t.main == true) == want then
				table.insert(sorted, t)
			end
		end
	end
	return sorted, root
end

return M
