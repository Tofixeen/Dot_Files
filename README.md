# dotfiles

My Arch Linux desktop on a ThinkPad T480: [dwl](https://codeberg.org/dwl/dwl), a small Wayland window manager, changed to look and move like macOS, with a menu bar, Dock, Spotlight and Control Center made in Quickshell.

**Contents:** [Install](#install) · [How it fits together](#how-it-fits-together) · [Shortcuts](#shortcuts) · [Change things](#change-things) · [Scripts](#scripts) · [Power](#power) · [Save changes](#save-changes)

## Install

Start from a plain Arch Linux with a normal user that may use `sudo`, plus `git` and `rsync`. Clone this repo to `~/.dotfiles`, then:

```sh
~/.dotfiles/install.sh all
```

It runs these steps. Each one also works alone (`install.sh home`) and can be repeated.

| Step | What it does |
|---|---|
| `repos` | Adds the CachyOS repositories (with their official script) and multilib |
| `packages` | Installs all programs with pacman and paru, builds Notes, pipx programs, VS Code extensions |
| `home` | Copies `home/`, downloads the WhiteSur icons, sets a plain `#222222` wallpaper and the colours |
| `look` | Cursor theme (AUR), GTK settings in dconf (theme, fonts, dark mode), settings of Notes, Calculator, rnote and Files, Microsoft fonts for Wine |
| `build` | Downloads scenefx 0.5, adds the local patch, compiles it, dwl, st and the bar's helpers |
| `floorp` | Makes the Floorp profile, downloads its extensions |
| `system` | Copies `system/` to `/`; the T480 files only on a T480 |
| `services` | Switches services on and off, sets groups, firewall and zsh as login shell |
| `login` | macOS login screen on tty1; `login-screen off` brings the text login back |

Replaced files are kept in `~/.dotfiles-backup-DATE`. A package that fails does not stop the rest; the list at the end names it. Then restart and log in on tty1: the desktop starts by itself.

Good to know:

- `doas` works without a password for your user afterwards (`system/common/etc/doas.conf`).
- NetworkManager is switched off; iwd handles Wi-Fi.
- Switch the Floorp extensions on once in its add-ons page.

Left to do by hand:

- MATLAB needs its own installer files and licence before the AUR package builds.
- Tell git who you are: `git config --global user.name "…"` and `user.email "…"`.
- Log in to the programs again. Copy keys, passwords, mail accounts, documents, uBlock settings and wallpapers yourself, then choose one with `set-wallpaper`.
- Boot loader (Limine), disk encryption, swap file and snapper: use `boot/` and `system/reference/` as a guide. These files are never installed, because a wrong disk id stops the machine from starting. Replace each `UUID` with your own (`lsblk -f`). In `mkinitcpio.conf`, `FILES=()` is emptied on purpose.

## How it fits together

Login screen on tty1 (greetd → cage → `~/.config/quickshell/macgreet`; tty2-6 keep the text login) → `~/.config/zsh/.zprofile` → `startdwl` (sets the environment) → `dwl` → `autostart.sh` (bar, wallpaper, clipboard history, idle lock).

| Part | Program | Where |
|---|---|---|
| Windows, animations, title bars, gestures | dwl + scenefx | `~/.config/src/dwl` |
| Lock screen; login screen (same face, installed with `login-screen install`) | Quickshell | `~/.config/quickshell/maclock`, `macgreet` |
| Menu bar, Dock, Spotlight, Control Center, notifications | Quickshell | `~/.config/quickshell/macbar` |
| Lock screen | Quickshell (swaylock if it fails) | `~/.config/quickshell/maclock` |
| Terminal | st | `~/.config/src/st` |
| Shell | zsh | `~/.config/zsh` |
| Editor | Neovim | `~/.config/nvim` |
| Browser | Floorp | `~/.floorp/migrated.dev-edition` |
| Files | superfile (terminal), Nautilus | `~/.config/superfile` |
| Notes, like Apple Notes | [Folio](https://github.com/toolstack/Folio) with a patch; notes are Markdown files in `~/Documents/Notes` | `~/.local/share/folio-macnotes`, look in `~/.config/gtk-4.0/gtk.css` |
| Calculator, like Apple's | gnome-calculator with its own key layout | `~/.local/share/mac-calculator` |
| App settings kept in dconf (Notes, Calculator, rnote, Files) | `install.sh look` | `look/apps.ini` in this repo |
| PDF editor | Papyrus (install it yourself in `~/.local/opt/papyrus`) with vim keys | `~/.local/share/papyrus-vim` |
| Colours of everything | `theme`, from the wallpaper | `~/.local/bin/look/theme` → `~/.cache/theme` |
| Power saving | TLP, `rapl-cap`, throttled | `/etc/tlp.d/01-power.conf`, `/usr/local/bin/rapl-cap` |

This repo is a **copy** of those files:

| Folder | What it holds |
|---|---|
| `home/` | Mirror of `$HOME`: `.config` with the sources of dwl and st, scripts, shell files, the Notaty add-on |
| `system/common/` | Files from `/etc` that fit any machine |
| `system/t480/` | Power, fan and driver files for a ThinkPad T480 |
| `boot/` | The config files of `/boot`: Limine with its kernel entries, systemd-boot, older versions; `LIST.txt` names every file there. Kernels, initramfs images and EFI programs are left out. To read, never installed |
| `system/reference/` | `mkinitcpio.conf`, kernel line, `fstab`; also snapper, locale, Docker, libvirt. Disk ids are masked. To read, never installed |
| `floorp/` | Browser look, `user.js` with my overrides (less memory, CPU and GPU), settings made inside Floorp, extensions |
| `packages/` | Lists of programs and services |

## Shortcuts

`Alt` is for windows, `Super` for programs. All of them are in `~/.config/src/dwl/config.h`, in the list `keys[]`.

### Windows

| Keys | Action |
|---|---|
| `Alt+Shift+Return` | Terminal |
| `Alt+Shift+C` | Close the window |
| `Alt+J` / `Alt+K` | Next / previous window |
| `Alt+Ctrl+J` / `Alt+Ctrl+K` | Move the window down / up in the stack |
| `Alt+Return` | Make it the main window |
| `Alt+H` / `Alt+L` | Main area narrower / wider |
| `Alt+Shift+H` / `Alt+Shift+L` | Window taller / shorter in its column |
| `Alt+Shift+O` | Reset that height |
| `Alt+I` / `Alt+D` | One more / one fewer main window |
| `Alt+N` / `Alt+Shift+N` | Minimise / bring the last one back |
| `F11` | Full screen, on its own desktop |
| `Alt+Shift+Space` | Floating on / off |
| `Alt+Space` | Next layout: Tile, Spiral, Dwindle, Floating, Monocle. To choose one: View menu of the bar |
| `Alt+B` | Show / hide the menu bar |
| `Alt+Shift+Q` | Quit dwl (log out) |

### Desktops and screens

| Keys | Action |
|---|---|
| `Alt+1` … `Alt+9` | Go to the desktop |
| `Alt+Shift+1` … `9` | Send the window there |
| `Alt+Ctrl+1` … `9` | Show that desktop as well |
| `Alt+Ctrl+Shift+1` … `9` | Show the window there as well |
| `Alt+Tab` | Previous desktop |
| `Alt+0` / `Alt+Shift+0` | Show all desktops / put the window on all |
| `Alt+,` / `Alt+.` | Focus the left / right screen |
| `Alt+Shift+,` / `Alt+Shift+.` | Send the window to the left / right screen |
| `Super+Up` | Mission Control |

### Mouse and touchpad

| Action | Result |
|---|---|
| Three fingers up / down | Mission Control / back |
| Three fingers sideways | Next or previous desktop |
| `Alt` + drag left / right button | Move / resize the window |
| `Alt` + middle click | Floating on / off |
| Drag an edge of a floating window | Resize it |
| Red, yellow, green button | Close, minimise, full screen |
| Pointer at the top or bottom edge in full screen | Menu bar with title bar, or the Dock |

### Hidden windows that come and go

| Keys | Window |
|---|---|
| `Alt+Y` | Terminal |
| `Alt+U` | File manager (superfile) |
| `Alt+X` | KeePassXC |

### Search and menus

| Keys | Action |
|---|---|
| `Super+Space` or `Alt+P` | Spotlight |
| `Super+F` | Find a file |
| `Super+Shift+M` | Clipboard history |
| `Super+;` | Emoji |
| `Super+O` | Search the web |
| `Super+A` | Passwords (`pass`) |
| `Super+N` | Wi-Fi menu |
| `Super+Shift+N` | Bluetooth devices (bluetui); switches Bluetooth on |
| `Super+Shift+Escape` | Power menu |

### Programs

| Keys | Program |
|---|---|
| `Super+Shift+B` | Floorp |
| `Super+E` | Nautilus |
| `Super+C` / `Super+Shift+C` | VS Code / Neovim |
| `Super+P` | Open a project: tmux with Neovim, a shell and lazygit |
| `Super+G` | Notes (`~/Documents/notes.md`) |
| `Super+T` / `Super+W` / `Super+D` | Telegram / WhatsApp / Discord (Serein) |
| `Super+S` / `Super+Shift+S` | Spotify (ncspot) / own music (rmpc) |
| `Super+Q` | Quran |
| `Super+V` | Play the copied link in mpv |
| `Super+=` | Calculator (`bc`) |
| `Super+Escape` / `Super+Shift+F3` | htop / s-tui |
| `Super+F1` / `Super+F3` | Calendar / three months in the terminal |
| `Super+F2` | Weather |

### Screen, sound, session

| Keys | Action |
|---|---|
| `Print` / `Shift+Print` / `Ctrl+Shift+Print` | Screenshot of an area / the screen / the window |
| `Super+R` | Record a part of the screen; again to stop |
| `Super+I` | Pick a colour, its code is copied |
| `Super+F5` / `Super+F6` / `Super+F7` | Draw on the screen (Inkpane): on or off / back to drawing / close and clear |
| `Super+H` | Colour correction of the panel on / off |
| `Super+Shift+H` | Night Shift on / off |
| `Super+L` | Lock |
| `Super+U` | Next wallpaper, folder after folder |
| `Super+Ctrl+U` | Previous wallpaper, back into the folder before |
| `Super+Shift+U` | The battery wallpaper (stays until `Super+U` or the next login) |
| `Super+Shift+L` | Suspend |
| `Right Ctrl+Right Shift` | English / Arabic keyboard |
| `Caps Lock` | Works as Escape |
| `Ctrl+Alt+F1` … `F12` | Text console; the desktop is on `F1` |

The volume, brightness, microphone, media, Wi-Fi and Bluetooth keys do what is printed on them.

### Terminal (st)

| Keys | Action |
|---|---|
| `Ctrl+Shift+C` / `Ctrl+Shift+V` | Copy / paste |
| `Shift+Insert`, middle click | Paste the selection |
| Wheel, `Shift+PageUp` / `Shift+PageDown` | Scroll |
| `Ctrl+Shift+PageUp` / `PageDown` / `Home` | Text bigger / smaller / normal |

The shell uses vi keys. Short commands are in `~/.config/zsh/aliasrc`, for example `i` install, `r` remove, `u` update.

### Neovim

The leader key is `Space`. Press it and wait: a list of the keys appears.

| Keys | Action |
|---|---|
| `Space f f` / `f g` / `f b` | Find files / text / open buffers |
| `Space e` | File manager |
| `Space g d` / `r n` / `c a` | Go to definition / rename / code action |
| `Space n n` / `n f` / `n s` | New note / find a note / search notes (Obsidian) |
| `Space t` | Terminal |
| `F5` / `F4` | Run the file / stop |
| `F6` / `F9` | Debug / breakpoint |
| `Ctrl+H` `J` `K` `L` | Move between windows and tmux panes |

## Change things

Always edit the **live** files in `~/.config` and `~/.local/bin`, never the copies in this repo: `sync.sh` would overwrite them.

### When does a change show?

| You changed | It shows |
|---|---|
| Quickshell files (`.qml`) | At once, when you save |
| `dwl` source or `config.h` | After compiling, logging out and in |
| `st` source or `config.h` | After compiling, in new windows |
| A script | The next time it runs |
| `autostart.sh`, `startdwl` | At the next login |
| Floorp `user.js` or CSS | When Floorp restarts |
| zsh files | In a new terminal |
| `/etc/tlp.d/01-power.conf` | After `doas tlp start` |

### Shortcuts, windows, animations (dwl)

1. Edit the settings:

   ```sh
   nvim ~/.config/src/dwl/config.h
   ```

2. Compile, keep the old program, put the new one in place:

   ```sh
   cd ~/.config/src/dwl
   rm -f dwl && make CFLAGS=-O2 dwl
   cp ~/.local/bin/dwl ~/.local/bin/dwl.old
   cp dwl ~/.local/bin/dwl.new && mv ~/.local/bin/dwl.new ~/.local/bin/dwl
   ```

3. Log out (`Alt+Shift+Q`) and log in again.

Two traps: `make install` writes to `/usr/local/bin`, which is not the dwl that runs. `make -B` replaces `config.h` with the default one.

**A new shortcut** needs a command and a line in `keys[]`. Check first that the key is free:

```c
static const char *gimpcmd[] = {"gimp", NULL};                /* with the other commands */
{SUPKEY | WLR_MODIFIER_SHIFT, XKB_KEY_g, spawn, {.v = gimpcmd}},   /* inside keys[] */
```

`MODKEY` is Alt, `SUPKEY` is Super; add Shift or Ctrl with `| WLR_MODIFIER_SHIFT` or `| WLR_MODIFIER_CTRL`. Write letters small, also with Shift.

**A rule for a program** (its desktop, or floating) is a line in `rules[]`. `1 << 3` is desktop 4, `0` is the current one; the fourth value is `1` for floating:

```c
{"gimp", NULL, 1 << 4, 0, -1, 0},   /* GIMP opens on desktop 5 */
```

`sleep 3; dwl-state` shows the name of the window you click meanwhile, as `appid`. Stop it with `Ctrl+C`.

| Setting in `config.h` | What it changes |
|---|---|
| `gappx`, `cornerradius`, `borderpx` | Gap between windows, round corners, border |
| `titlepx`, `titlefont` | Title bar height and font |
| `animms`, `slidems`, `minms`, `closems` | Speed of opening, desktop change, minimising, closing; `animms = 0` means no animations |
| `shadowblur`, `blurradius`, `blurpasses` | Shadows and glass; `0` switches them off |
| `floatw`, `floath` | Size of large floating windows, as part of the screen |
| `saverfps`, `batteryfps` | Most redraws per second in Low Power / on battery; `0` means no limit |
| `swipewide`, `swipehigh` | How far the fingers must move |
| `natural_scrolling`, `tap_to_click`, `accel_speed` | Touchpad |
| `xkb_rules` | Keyboard languages (also set in `startdwl`) |
| `repeat_rate`, `repeat_delay` | Key repeat |

The rest of the code: `dwl.c` main part, `title.h` title bar, `genie.h` minimise effect, `mission.h` Mission Control and gestures, `space.h` full screen, `edge.h` resizing, `fibonacci.h` Spiral and Dwindle layouts, `dock.h` link to the Dock, `panelcolor.h` screen colours and Night Shift. Each file explains itself at the top.

### Menu bar, Dock, Spotlight (Quickshell)

Files in `~/.config/quickshell/macbar`:

| File | Part |
|---|---|
| `shell.qml` | Start, shared state and switches |
| `Bar.qml` | Menu bar and all its menus |
| `Dock.qml`, `DockFan.qml`, `DockPeek.qml` | Dock, Downloads stack, window list of a program |
| `Spotlight.qml`, `AppsGrid.qml` | Search, grid of programs |
| `ControlCenter.qml`, `Widgets.qml` | Control Center, widgets behind the clock |
| `Notifications.qml`, `NotifCard.qml`, `Osd.qml` | Notifications, volume and brightness display |
| `Wifi.qml`, `AuthDialog.qml` | Wi-Fi, password windows |
| `Theme.qml` | Colours and how clear the glass is |
| `helper/` | Two small C programs, for dwl and for iwd |

- To remove something from the bar, delete its `BarItem` line near the end of `Bar.qml`.
- Dock size, magnifying and hiding: right-click the line in the Dock. The values are kept in `~/.local/state/macbar/dock.json`.
- If the bar disappears after an edit, `qs log -c macbar` names the line with the mistake.
- Create a new `.qml` file before you use its name in another one.
- Restart it: `qs kill -c macbar; qs -c macbar -d`

### Wallpaper and colours

```sh
set-wallpaper ~/Pictures/wallpapers/some.jpg   # changes the picture and all colours
theme ~/Pictures/wallpapers/some.jpg -f        # only makes the colours again
```

`theme` finds the strongest colour of the picture and writes one file per program to `~/.cache/theme`. Change `look/theme` to use other colours; changes in `~/.cache/theme` are lost.

### Terminal (st)

Font, transparency (`alpha`), border and keys are in `~/.config/src/st/config.h`:

```sh
cd ~/.config/src/st
rm -f st *.o && make st
cp st ~/.local/bin/st.new && mv ~/.local/bin/st.new ~/.local/bin/st
```

### Night Shift, screens, programs at login

- Night Shift: `nightshift warm 3800` sets how warm (2700 to 6000), `nightshift auto` follows the sun until logout. It is off at login.
- Screens: `~/.config/kanshi/config`. `wlr-randr` lists the names.
- Programs at login: add a line that ends with `&` to `~/.local/bin/session/autostart.sh`. The times until locking and screen off are there too.
- Default programs for file types: `~/.config/mimeapps.list`.

### Floorp

Put your own settings in `user.js` in the profile folder; it wins over the settings page at every start. The look is in `chrome/userChrome.css` (Floorp itself) and `chrome/userContent.css` (pages). `chrome/colors.css` is written by `theme`.

## Scripts

They live in `~/.local/bin`, sorted into folders, with a link per command beside them. Everything calls the short name (`~/.local/bin/shot`), so a script can move to another folder if its link is updated.

| Folder | Scripts |
|---|---|
| `session/` | `startdwl`, `autostart.sh`, `lock.sh` |
| `look/` | `set-wallpaper`, `theme`, `nightshift`, `lockwall` (picture for the lock screen) |
| `menus/` | `launcher`, `launcher-calc`, `dmenu` (drawn by rofi), clipboard, emoji, file and web search, passwords, power |
| `bar/` | `bar-toggle`, `toggle-layout.sh`, `calweather.sh` |
| `status/` | Numbers shown in the bar; the `.c` files are compiled by `install.sh build` |
| `bluetooth/` | On and off, device list, connecting |
| `multimedia/` | `shot`, `record`, `pickcolor`, `media` (media keys) |
| `apps/` | `project`, `webapp`, `spf`, `mpv-stream-menu`, `inkpane-ctl.sh`, `quran.sh`, `gpu-monitor`, `xfreerdp3` |
| `dev/` | `dwl-bench.sh`, measures the cost of animations |

Add your own:

```sh
nvim ~/.local/bin/apps/hello
chmod +x ~/.local/bin/apps/hello
ln -s apps/hello ~/.local/bin/hello
```

## Power

`rapl-cap` picks one of three modes when the charger is plugged in or out, and tells TLP:

| Mode | When | Processor |
|---|---|---|
| `ac` | Charger in | Up to 100 %, turbo |
| `saver` (Low Power) | Default on battery, always at 30 % or less | Up to 40 %, no turbo, no hyper-threading |
| `battery` | On battery with Low Power switched off | Up to 60 %, no turbo |

- See the mode: `cat /run/power-mode`
- Switch Low Power: battery menu in the bar, or `power-saver`. It holds until the charger is plugged in or out.
- Charge limit: `doas charge-mode desk` (80 %), `full` (100 %) or `status`
- Limits: `CPU_MAX_PERF_ON_*` in `/etc/tlp.d/01-power.conf`. `PRF` is charger, `BAL` is battery, `SAV` is Low Power.

## Save changes

```sh
~/.dotfiles/sync.sh       # copies the live files here, updates the program lists
cd ~/.dotfiles
git diff                  # look at it
git add -A && git commit -m "Update" && git push
```

`sync.sh` copies only what it lists. **A new program's settings must be added there**, in the list near the top. Logins, browser data and caches stay out, and the script stops if something looks like a password or key. Keep it that way: check `git diff` before each push.
