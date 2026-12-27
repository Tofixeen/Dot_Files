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
