-- lua/devtools/defaults.lua — the built-in commands of every language
--
-- These are written once to ~/dev/runner/languages/<filetype>.conf, and that is
-- the place to change them. This table only matters for files that do not exist
-- there yet (or were deleted to get the default back).
--
-- { needs, package, debug, build = { lines }, run = "...", sections = { name = { when, build, run } } }

local function program(title, needs, package, build)
	return { title = title, needs = needs, package = package, debug = "native", build = build, run = "{out}" }
end

local function script(title, needs, package, run, debug)
	return { title = title, needs = needs, package = package, debug = debug, run = run }
end

local asm_sections = {
	main = {
		when = "the program has a main label: linked with the C library",
		build = { "nasm -f elf64 -g -F dwarf {file} -o {out}.o", "cc -no-pie -g {out}.o -o {out}" },
		run = "{out}",
	},
	gnu = {
		when = "GNU syntax (.globl) with _start",
		build = { "cc -c -g {file} -o {out}.o", "ld {out}.o -o {out}" },
		run = "{out}",
	},
	gnu_main = {
		when = "GNU syntax (.globl) with main",
		build = { "cc -no-pie -g {file} -o {out}" },
		run = "{out}",
	},
}
local asm =
	program("Assembly", "nasm cc", "nasm", { "nasm -f elf64 -g -F dwarf {file} -o {out}.o", "ld {out}.o -o {out}" })
asm.sections = asm_sections

local typescript = script("TypeScript", "tsx bun deno node", "deno", "{typescript} {file}", "node")
local jsx = script("React component (JSX/TSX)", "tsx bun deno", "deno", "{typescript} {file}", "node")
local bash = script("Bash script", "bash", "bash", "bash {file}", "bash")

return {
	-- ---- Compiled ------------------------------------------------------------
	c = program("C", "cc", "gcc", {
		"cc -std=c17 -O0 -g -Wall -Wextra {flags} {sources} -o {out} {libs} -lm -pthread",
	}),
	cpp = program("C++", "c++", "gcc", {
		"c++ -std=c++20 -O0 -g -Wall -Wextra {flags} {sources} -o {out} {libs} -lm -pthread",
	}),
	rust = {
		title = "Rust",
		needs = "cargo rustc",
		package = "rust",
		debug = "native",
		build = { "rustc -g {file} -o {out}" },
		run = "{out}",
		sections = {
			cargo = {
				when = "the file is in a Cargo project",
				build = { "cargo build {target}" },
				run = "cargo run --quiet {target} --",
			},
		},
	},
	go = {
		title = "Go",
		needs = "go",
		package = "go",
		debug = "go",
		run = "go run {file}",
		sections = {
			module = { when = "a main package in a project with go.mod", run = "cd {dir} && go run ." },
			library = { when = "another package of a project: runs the project", run = "go run ." },
			test = { when = "a _test.go file", run = "cd {dir} && go test -v ." },
		},
	},
	java = {
		title = "Java",
		needs = "javac",
		package = "jdk-openjdk",
		debug = "java",
		build = {
			"mkdir -p {classes}",
			"javac -g {flags} -cp {classpath} -sourcepath {source_root} -d {classes} {file}",
		},
		run = "java {flags} -cp {classpath} {class}",
		sections = {
			test = {
				when = "a JUnit test class: compiles all sources, then runs its tests",
				build = {
					"mkdir -p {classes}",
					"find {source_root} -name '*.java' -exec javac -g -cp {classpath} -d {classes} {} +",
				},
				run = "java -cp {classpath} org.junit.platform.console.ConsoleLauncher execute"
					.. " --disable-banner --details=tree --select-class={class}",
			},
		},
	},
	kotlin = {
		title = "Kotlin",
		needs = "kotlinc",
		package = "kotlin",
		build = { "kotlinc {file} -include-runtime -d {out}.jar" },
		run = "java -jar {out}.jar",
	},
	cs = {
		title = "C#",
		needs = "dotnet",
		package = "dotnet-sdk",
		debug = "dotnet",
		run = "dotnet run {file}",
		sections = { project = { when = "there is a .csproj", run = "dotnet run --project {project}" } },
	},
	fsharp = {
		title = "F#",
		needs = "dotnet",
		package = "dotnet-sdk",
		debug = "dotnet",
		run = "dotnet fsi {file}",
		sections = { project = { when = "there is a .fsproj", run = "dotnet run --project {project}" } },
	},
	haskell = program("Haskell", "ghc", "ghc", { "ghc -O0 -g -outputdir {out}-obj {file} -o {out}" }),
	zig = program("Zig", "zig", "zig", { "zig build-exe {file} -femit-bin={out}" }),
	nim = program("Nim", "nim", "nim", { "nim c --debugger:native --nimcache:{out}-cache -o:{out} {file}" }),
	crystal = program("Crystal", "crystal", "crystal", { "crystal build --debug {file} -o {out}" }),
	odin = program("Odin", "odin", "odin", { "odin build {file} -file -debug -out:{out}" }),
	d = program("D", "ldc2", "ldc", { "ldc2 -g {file} -of={out}" }),
	v = program("V", "v", "vlang (AUR)", { "v -g -o {out} {file}" }),
	swift = program("Swift", "swiftc", "swift-bin (AUR)", { "swiftc -g {file} -o {out}" }),
	pascal = program("Pascal", "fpc", "fpc", { "mkdir -p {out}-obj", "fpc -g -gw -FU{out}-obj -o{out} {file}" }),
	fortran = program("Fortran", "gfortran", "gcc-fortran", { "gfortran -g -O0 -Wall {file} -o {out}" }),
	ada = program("Ada", "gnatmake", "gcc-ada", { "mkdir -p {out}-obj", "gnatmake -g -D {out}-obj -o {out} {file}" }),
	cobol = program("COBOL", "cobc", "gnucobol (AUR)", { "cobc -x -g -o {out} {file}" }),
	asm = asm,
	nasm = asm,

	-- ---- Scripts -------------------------------------------------------------
	python = script("Python", "python3 python", "python", "{python} {file}", "python"),
	javascript = script("JavaScript", "node bun deno", "nodejs", "{javascript} {file}", "node"),
	typescript = typescript,
	javascriptreact = jsx,
	typescriptreact = jsx,
	coffee = script("CoffeeScript", "coffee", "coffeescript", "coffee {file}"),
	lua = script("Lua", "lua luajit", "lua", "{lua} {file}", "lua"),
	sh = bash,
	bash = bash,
	zsh = script("Zsh script", "zsh", "zsh", "zsh {file}"),
	fish = script("Fish script", "fish", "fish", "fish {file}"),
	ruby = script("Ruby", "ruby", "ruby", "ruby {file}", "ruby"),
	perl = script("Perl", "perl", "perl", "perl {file}", "perl"),
	php = script("PHP", "php", "php (and xdebug to debug)", "php {file}", "php"),
	r = script("R", "Rscript", "r", "Rscript {file}"),
	julia = script("Julia", "julia", "julia", "julia {file}"),
	octave = script("Octave", "octave", "octave", "octave {file}"),
	matlab = script("MATLAB (runs in Octave)", "octave", "octave", "octave {file}"),
	tcl = script("Tcl", "tclsh", "tcl", "tclsh {file}"),
	ps1 = script("PowerShell", "pwsh", "powershell-bin (AUR)", "pwsh -File {file}"),
	awk = script("AWK", "awk", "gawk", "awk -f {file}"),
	groovy = script("Groovy", "groovy", "groovy", "groovy {file}"),
	raku = script("Raku", "raku", "rakudo (AUR)", "raku {file}"),
	nu = script("Nushell", "nu", "nushell", "nu {file}"),
	dart = script("Dart", "dart", "dart", "dart run {file}", "dart"),
	haxe = script("Haxe", "haxe", "haxe", "cd {dir} && haxe --run {stem}"),
	ocaml = script("OCaml", "ocaml", "ocaml", "ocaml {file}"),
	elixir = script("Elixir", "elixir", "elixir", "elixir {file}"),
	erlang = script("Erlang", "escript", "erlang", "escript {file}"),
	gleam = script("Gleam", "gleam", "gleam", "gleam run"),
	clojure = script("Clojure", "clojure", "clojure", "clojure -M {file}"),
	scala = script("Scala", "scala scala-cli", "scala (AUR)", "{scala} {file}"),
	scheme = script("Scheme (Guile)", "guile", "guile", "guile --no-auto-compile {file}"),
	racket = script("Racket", "racket", "racket", "racket {file}"),
	lisp = script("Common Lisp", "sbcl", "sbcl", "sbcl --script {file}"),
	janet = script("Janet", "janet", "janet", "janet {file}"),
	prolog = script("Prolog", "swipl", "swi-prolog", "swipl {file}"),

	-- ---- Documents and data --------------------------------------------------
	qml = script("QML (Qt Quick)", "qml6 qml", "qt6-declarative", "{qml} {file}"),
	html = script("HTML: opens the browser", "xdg-open", "xdg-utils", "xdg-open {file}"),
	svg = script("SVG: opens the viewer", "xdg-open", "xdg-utils", "xdg-open {file}"),
	tex = {
		title = "LaTeX",
		needs = "latexmk",
		package = "texlive-binextra",
		build = { "cd {dir} && latexmk -pdf -interaction=nonstopmode -outdir={out}-tex {stem}" },
		run = "xdg-open {out}-tex/{stem}.pdf",
	},
	typst = {
		title = "Typst",
		needs = "typst",
		package = "typst",
		build = { "typst compile {file} {out}.pdf" },
		run = "xdg-open {out}.pdf",
	},
	dot = {
		title = "Graphviz",
		needs = "dot",
		package = "graphviz",
		build = { "dot -Tsvg {file} -o {out}.svg" },
		run = "xdg-open {out}.svg",
	},
	make = script("Makefile", "make", "make", "make -f {file}"),
	vim = script("Vim script", "nvim", "neovim", "nvim --clean --headless -S {file} +qa"),
}
