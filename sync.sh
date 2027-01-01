#!/bin/bash
# Copy the live configuration into this repo. Run it, look at "git diff", commit.
# Only what is listed here is copied: logins, browser profiles and app caches stay out.
set -euo pipefail
R=$(cd "$(dirname "$0")" && pwd); D=$R/home; C=$HOME/.config
cp1() { mkdir -p "$D/$(dirname "$1")"; [ ! -e "$HOME/$1" ] || cp -aT "$HOME/$1" "$D/$1"; }
dir() { mkdir -p "$D/$1"; [ ! -d "$HOME/$1" ] || rsync -a --delete --delete-excluded "${@:2}" "$HOME/$1/" "$D/$1/"; }
junk=(--exclude=.git --exclude=.github --exclude=__pycache__ --exclude='*.bak*' --exclude='*.orig' --exclude='*.rej' --exclude='*.o' --exclude='*.lock')

# shell and toolkit files in the home folder
for f in .zshenv .bashrc .bash_profile .profile .vimrc .gtkrc-2.0 .drirc .gdbinit; do cp1 "$f"; done
# which cursor theme is the default one (the cursors are Apple's: install.sh gets them from the AUR)
for f in .icons .local/share/icons; do cp1 "$f/default/index.theme"; done
# GTK settings kept in dconf: theme, fonts, cursor, dark mode, window buttons
mkdir -p "$R/look"
{ for p in interface wm/preferences; do
	echo "[$p]"; dconf dump "/org/gnome/desktop/$p/" | sed '1d;/^$/d'; echo
done; } >"$R/look/gsettings.ini"
# Settings the Dock apps keep in dconf: Notes (Folio), Calculator, rnote, Files, Papers.
# Left out: which note or folder was open, calculations made, window sizes.
for p in com/toolstack/Folio org/gnome/calculator com/github/flxzt/rnote org/gnome/nautilus org/gnome/papers; do
	dconf dump "/$p/" | awk -v p="$p" '
		/^\[/ { n = substr($0, 2, length($0) - 2); skip = n ~ /[Ww]indow-?[Ss]tate/; if (!skip) print "[" p (n == "/" ? "" : "/" n) "]"; next }
		skip || /^(history-tape|workspace-list|selected-workspace-index|window-[a-z]+|is-maximized|migrated-[a-z-]+)=/ { next }
		{ print }'
done >"$R/look/apps.ini"
# Wine has its standard look; only the fonts added with winetricks are listed
grep -xE 'corefonts|tahoma|allfonts|cjkfonts|fontsmooth=.*' "$HOME/.wine/winetricks.log" 2>/dev/null | sort -u >"$R/look/winetricks.txt" || true

# desktop, terminal programs
for d in quickshell systemd zsh fastfetch nvim tmux foot mako rofi satty inkpane mpv rmpc mpd \
	spotifyd sioyek superfile btop htop kanshi fontconfig lazygit paru \
	xdg-desktop-portal xdg-desktop-portal-wlr xsettingsd qt5ct qt6ct gtk-3.0 gtk-4.0 \
	easyeffects featherpad flameshot libfm pcmanfm; do
	dir ".config/$d" "${junk[@]}" --exclude=.zcompdump --exclude=bookmarks \
		--exclude='displays/[!0]*' --exclude=helper/dwl-state --exclude=helper/iwd-wifi --exclude=helper/paste-key --exclude=helper/screen-power
done
# which apps are in the Dock, its size and side; the switches of the menus
cp1 .local/state/macbar/dock.json
for f in deskswitches power-button mimeapps.list electron-flags.conf electron42-flags.conf electron43-flags.conf ncspot/config.toml \
	aerc/aerc.conf aerc/binds.conf OpenTabletDriver/settings.json falkon/plugins/notaty \
	qalculate/qalc.cfg qalculate/qalculate-gtk.cfg xournalpp/{settings.xml,toolbar.ini,palette.gpl} \
	inkscape/preferences.xml kicad/10.0/kicad_common.json \
	obs-studio/basic/profiles/Untitled/basic.ini; do cp1 ".config/$f"; done
sed -i '/name="lastOpenPath"/d' "$D/.config/xournalpp/settings.xml"
# VS Code: the database extension keeps connections (with passwords) in the settings, they stay out
code="$D/.config/Code - OSS/User"; mkdir -p "$code"
jq 'with_entries(select(.key | test("connection"; "i") | not))' "$C/Code - OSS/User/settings.json" >"$code/settings.json"
cp1 ".config/Code - OSS/User/keybindings.json"

# launchers written by hand
for f in userapp-Floorp-0HG6T3 cambridge matlab nvim opentabletdriver r xgps xgpsspeed zathura org.gnome.Calculator onlyoffice-desktopeditors papyrus; do cp1 ".local/share/applications/$f.desktop"; done
# own browser extension (Floorp, Falkon)
dir notaty --exclude=node_modules --exclude=.git
# commands Neovim uses to build and run each language (not the built programs)
dir dev/runner --exclude=/programs

# sources with local changes; the upstream .gitignore goes too, it would hide config.h
for s in dwl st dwl-cyclelayout; do
	dir ".config/src/$s" "${junk[@]}" --exclude=.gitignore --exclude=.gitea --exclude=.forgejo --exclude=bench \
		--exclude='*-protocol.[ch]' --exclude="/$s"
done

# scripts; compiled programs are built by install.sh
for d in session look menus bar bluetooth multimedia apps dev; do dir ".local/bin/$d"; done
rsync -a "$HOME/.local/bin/undo/" "$R/undo/"
dir .local/bin/status --exclude={battery_status,cpu_usage,gpu_usage,ram_usage,rec_procs}
find "$D/.local/bin" -maxdepth 1 \( -type l -o -type f \) -delete
for p in "$HOME"/.local/bin/*; do
	n=${p##*/}
	if [ -L "$p" ]; then case $(readlink "$p") in /*) ;; *) cp1 ".local/bin/$n" ;; esac; fi
done

dir .local/share/yt-fps
# recipe of the pavucontrol build that does not crash when it is closed (until the fix is in a release)
dir .local/share/pavucontrol-fix
# Calculator key layout, and the recipe of the Notes app (Folio with a patch; build it with makepkg -si)
dir .local/share/mac-calculator
dir .local/share/folio-macnotes --include=PKGBUILD --include=macnotes.patch --exclude="*"
# OnlyOffice: less work while idle (calm.so is built by install.sh). Papyrus: own vim keys, without the
# program's DLLs (refs/): they are not ours to publish
dir .local/share/onlyoffice-calm --exclude=calm.so
dir .local/share/papyrus-vim --exclude=refs --exclude='*.dll' --exclude=bin --exclude=obj

# Floorp look (the profile itself stays out)
for p in "$HOME"/.floorp/*.dev-edition; do
	mkdir -p "$R/floorp"; cp -a "$p"/chrome/*.css "$p/user.js" "$R/floorp/"
	jq -r '.addons[] | select(.location == "app-profile") | "\(.id)\t\(.defaultLocale.name)"' \
		"$p/extensions.json" | LC_ALL=C sort >"$R/floorp/extensions.txt"
	# own changes to user.js (arkenfox), its updater, containers, programs for file types
	cp "$p"/{user-overrides.js,updater.sh,containers.json,handlers.json} "$R/floorp/"
	# settings made inside Floorp: toolbar, design, gestures, shortcuts, sidebar, workspaces, privacy.
	# Counters, ids and history stay out; what user.js sets already is not repeated.
	grep -E '^user_pref\("(floorp\.(browser|chrome-extras|commandPalette|design|keyboardshortcut|mousegesture|newtab|panelSidebar|tabs|workspaces)|noraneko\.|browser\.(uiCustomization\.state|ipProtection\.enabled|urlbar\.(suggest|placeholderName))|sidebar\.(main\.tools|visibility)|general\.autoScroll|gl\.|media\.ffvpx|privacy\.(fingerprintingProtection|globalprivacycontrol\.enabled|query_stripping|bounceTrackingProtection\.mode|annotate_channels|trackingprotection\.(emailtracking|consentmanager))|widget\.gtk|xpinstall\.whitelist|extensions\.(activeThemeID|quarantineIgnoredByUser)|dom\.(ipc|forms)|content\.notify|accessibility|signon\.firefoxRelay\.feature)' "$p/prefs.js" |
		grep -vE 'commandFrequency|recentCommands|lastRun|device-id|[Bb]ackup' |
		awk -F'"' 'NR == FNR { if (/^user_pref/) set[$2] = 1; next } !($2 in set)' "$p/user.js" - >"$R/floorp/prefs.js"
	cp "$p/extensions/notaty@highlighter.app.xpi" "$R/floorp/"   # own add-on, not on addons.mozilla.org
done

# system files: common/ fits any machine, t480/ only this ThinkPad, reference/ is never installed
rm -rf "$R/system"
sys() { # sys FOLDER FILE...
	local to=$R/system/$1 f; shift
	for f; do
		[ -L "$f" ] || [ -r "$f" ] || { echo "sync: skipped $f (missing or unreadable)" >&2; continue; }
		mkdir -p "$to$(dirname "$f")"; cp -Pp "$f" "$to$f"
	done
}
sys common /etc/{doas.conf,environment,locale.conf,makepkg.conf,paru.conf,spotify-launcher.conf,sysctl.conf} \
	/etc/default/earlyoom /etc/iwd/main.conf /etc/modules-load.d/msr.conf /etc/profile.d/ccache.sh \
	/etc/scx_loader/config.toml \
	/etc/sysctl.d/{50-security,90-memory-optimization,99-bbr,99-hardening,99-responsiveness,99-splitlock}.conf \
	/etc/systemd/{journald.conf,zram-generator.conf} /etc/systemd/zram-generator.d/zram.conf \
	/etc/systemd/{journald,resolved,coredump}.conf.d/*.conf /etc/tmpfiles.d/{khugepaged-powersave,ksm,thp}.conf \
	/etc/xdg/reflector/reflector.conf /etc/zsh/zshenv \
	/etc/udev/rules.d/70-xppen-plugged.rules   # starts OpenTabletDriver (its part in home/ needs this one)
sys t480 /etc/{tlp,throttled,thinkfan}.conf /etc/tlp.d/01-power.conf /etc/lact/config.yaml \
	/etc/X11/xorg.conf /etc/X11/xorg.conf.d/20-intel.conf \
	/etc/systemd/system/{deep-idle,rapl-cap,powertop,powertop-autotune}.service \
	/etc/systemd/system/deep-idle.service.d/hibernate.conf /etc/udev/rules.d/*.rules \
	/etc/modprobe.d/{audio-powersave,bbswitch,blacklist,cpufreq_stats,i915,iwlwifi_powersave,msr,nobluetooth,t480-extreme-blacklist,thinkfan}.conf \
	/etc/sysctl.d/99-zen-t480.conf /usr/local/bin/{deep-idle,rapl-cap,power-saver,charge-mode}
rm -f "$R/system/t480/etc/udev/rules.d/70-xppen-plugged.rules"   # is in common/
# boot, disks, snapshots, a few services: to read, never installed. This goes to a public repo, so ids of
# disks and of this machine are masked and the line with the disk key is emptied. Never add the key itself.
mask() { sed -E 's/[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}/UUID/g; s/UUID=[0-9A-F]{4}-[0-9A-F]{4}/UUID=UUID/g; s/\b[0-9a-f]{32}\b/MACHINE-ID/g'; }
ref() { # ref FILE [FILTER...]: masked copy, read as root where needed
	local f=$1 to=$R/system/reference$1 text; shift
	text=$(cat "$f" 2>/dev/null || doas -n cat "$f") || { echo "sync: skipped $f (missing or needs root)" >&2; return 0; }
	mkdir -p "$(dirname "$to")"; printf '%s\n' "$text" | "${@:-cat}" | mask >"$to"
}
# /boot goes to boot/: every config file, and LIST.txt with all files there. NEVER copy the initramfs images:
# the disk key is inside them. Kernels, EFI programs and microcode come from packages; random-seed is secret.
rm -rf "$R/boot"; mkdir -p "$R/boot"
doas -n find /boot -type f \( -name '*.conf*' -o -name entries.srel \) -size -2M -printf '%P\n' | sort | while IFS= read -r f; do
	[ "$f" != limine.conf.old ] || continue   # the tool's own copy of the last limine.conf
	mkdir -p "$R/boot/$(dirname "$f")"
	# without the snapshot entries: they point to snapshots on this disk and change every hour
	doas -n cat "/boot/$f" | awk '/^ *\/\/Snapshots/ {skip = 1; next} /^ *\/\/?[^\/]/ {skip = 0} !skip' | mask >"$R/boot/$f"
done
doas -n find /boot -mindepth 1 -not -path '*/limine_history/*' -printf '%P%y\n' | sed -E 's/d$/\//; s/f$//' | mask | sort >"$R/boot/LIST.txt"
[ -s "$R/boot/limine.conf" ] || { echo "STOP: /boot could not be read (needs doas)." >&2; exit 1; }
ref /etc/mkinitcpio.conf sed -E 's|^FILES=\(.*cryptsetup-keys.*\)|FILES=()|; /^# LUKS unlock keyfile/d'
for f in /etc/{fstab,vconsole.conf,locale.gen,limine-entry-tool.conf,limine-snapper-sync.conf} \
	/etc/conf.d/snapper /etc/snapper/configs/{root,home} /etc/docker/daemon.json /etc/libvirt/libvirtd.conf; do ref "$f"; done
mask </proc/cmdline >"$R/system/reference/kernel-cmdline"

# what is installed: chosen packages, plus optional ones nothing strictly requires (e.g. imagemagick)
P=$R/packages; mkdir -p "$P"; export LC_ALL=C
# the last ones: several packages could fill the same need, name the one used here
{ pacman -Qqen; pacman -Qqdttn; echo noto-fonts-emoji   # here it is a file in ~/.local/share/fonts
	pacman -Qq intel-compute-runtime zlib-ng-compat lib32-zlib-ng-compat vulkan-intel lib32-vulkan-intel jdk-openjdk nodejs-lts-krypton qt6-multimedia-ffmpeg 2>/dev/null || true; } | sort -u >"$P/pacman.txt"
{ pacman -Qqem; pacman -Qqdttm || true; } | grep -vx folio-macnotes | sort -u >"$P/aur.txt"
code --list-extensions 2>/dev/null | sort >"$P/code-extensions.txt" || true
pipx list --short 2>/dev/null | cut -d' ' -f1 >"$P/pipx.txt" || true
# services switched on or off by hand (state differs from the preset)
systemctl list-unit-files --state=enabled --no-legend | awk '$3 == "disabled" {print $1}' | sort >"$P/services-enabled.txt"
systemctl list-unit-files --state=masked --no-legend | awk '{print $1}' | grep -v '^dbus-org' | sort >"$P/services-masked.txt"

# last guard before a commit: no disk ids, no logins, and not your own mail address
if grep -rIlE '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}|cryptsetup-keys' "$R/system/reference" "$R/boot"; then
	echo "STOP: the files above still hold a disk id or the place of the disk key." >&2; exit 1
fi
me=$(git config --global user.email || true)
if [ -n "$me" ] && grep -rIlF --exclude-dir=.git "$me" "$R"; then
	echo "STOP: the files above contain your mail address." >&2; exit 1
fi
if grep -rIlE --exclude-dir=.git --exclude=sync.sh 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30}|sk-ant-[A-Za-z0-9]|"password": *"[^"]+"|saved_credentials|"RestoreToken"' "$R"; then
	echo "STOP: the files above look like they hold a login. Do not commit them." >&2; exit 1
fi
echo "Synced. Next: cd $R && git status"
