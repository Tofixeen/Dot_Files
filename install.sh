#!/bin/bash
# Set up this desktop on an Arch Linux machine. Run as your normal user, not as root.
#   install.sh all        every step below, in this order
#   install.sh repos      add the CachyOS repositories and multilib
#   install.sh packages   install the programs: pacman, AUR (paru), pipx, VS Code extensions
#   install.sh home       copy home/ to $HOME, icons, plain wallpaper, colours
#   install.sh look       cursor, GTK settings (dconf), fonts for Wine
#   install.sh build      compile scenefx, dwl, st and the helpers of the bar into ~/.local
#   install.sh floorp     Floorp profile: look, settings, extensions
#   install.sh system     copy system/ to / (T480 files only on a T480)
#   install.sh services   switch services on and off, groups, login shell
#   install.sh login      macOS login screen on tty1 (needs packages and home; "login-screen off" undoes it)
# Every step can be repeated. Replaced files go to ~/.dotfiles-backup-DATE.
set -euo pipefail
R=$(cd "$(dirname "$0")" && pwd)
B=$HOME/.local/bin
OLD=$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)
DESTROOT=${DESTROOT:-}   # for tests: "system" writes below this folder, without root
ME=$(id -un)
FAILED=()

say() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; FAILED+=("$*"); }
root() {
	if [ -n "$DESTROOT" ]; then "$@"
	elif [ -e /etc/doas.conf ] && command -v doas >/dev/null; then doas "$@"
	else sudo "$@"; fi
}
t480() { grep -qs 'ThinkPad T480$' /sys/class/dmi/id/product_version; }
have() { pacman -Qq "$1" >/dev/null 2>&1; }

repos() {
	say "Repositories"
	if ! grep -q '^\[cachyos' /etc/pacman.conf; then
		# the official script picks the right repository for the processor
		local t; t=$(mktemp -d)
		curl -fL https://mirror.cachyos.org/cachyos-repo.tar.xz | tar -xJ -C "$t"
		(cd "$t/cachyos-repo" && root ./cachyos-repo.sh)
		rm -rf "$t"
	fi
	root sed -i -e 's/^#\(Color\|VerbosePkgLists\)$/\1/' -e 's/^#\?ParallelDownloads.*/ParallelDownloads = 8/' \
		-e '/^#\[multilib\]$/,/^#Include/s/^#//' /etc/pacman.conf
	grep -q '^ILoveCandy' /etc/pacman.conf || root sed -i '/^ParallelDownloads/a ILoveCandy' /etc/pacman.conf
	root pacman -Syu --noconfirm
}

packages() {
	say "Packages from the repositories"
	local want skip=() p t; t=$(mktemp -d)
	LC_ALL=C sort -u "$R/packages/pacman.txt" >"$t/want"
	# boot loader tools and extra kernels only where Limine already starts the machine
	if ! have limine; then
		grep -E '^(limine|linux-(cachyos|zen)|snap-pac$|sbctl$)' "$t/want" >"$t/boot" || true
		grep -vxFf "$t/boot" "$t/want" >"$t/w" && mv "$t/w" "$t/want"
		echo "This machine does not use Limine, left out: $(paste -sd' ' "$t/boot")"
	fi
	# the font of the bar and the title bars
	echo inter-font >>"$t/want"; LC_ALL=C sort -u -o "$t/want" "$t/want"
	# one unknown name would stop pacman for all
	pacman -Slq | LC_ALL=C sort -u >"$t/known"
	mapfile -t skip < <(LC_ALL=C comm -23 "$t/want" "$t/known")
	for p in "${skip[@]}"; do warn "package $p is not in the repositories"; done
	mapfile -t want < <(LC_ALL=C comm -12 "$t/want" "$t/known")
	root pacman -S --needed --noconfirm "${want[@]}"

	say "Packages from the AUR"
	if ! command -v paru >/dev/null; then
		git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$t/paru"
		(cd "$t/paru" && makepkg -si --noconfirm)
	fi
	# one at a time: a package that fails must not stop the others
	while read -r p; do
		have "$p" || paru -S --needed --noconfirm --skipreview "$p" </dev/null || warn "AUR package $p failed (paru -S $p)"
	done <"$R/packages/aur.txt"

	say "Notes (Folio with a patch)"
	if ! have folio-macnotes; then
		cp -r "$R/home/.local/share/folio-macnotes" "$t/notes"
		(cd "$t/notes" && makepkg -sir --noconfirm </dev/null) || warn "Notes failed (makepkg -si in ~/.local/share/folio-macnotes)"
	fi

	say "pipx programs and VS Code extensions"
	while read -r p; do pipx install "$p" </dev/null || warn "pipx: $p failed"; done <"$R/packages/pipx.txt"
	while read -r p; do code --install-extension "$p" </dev/null >/dev/null || warn "VS Code extension $p failed"; done <"$R/packages/code-extensions.txt"
	rm -rf "$t"
}

home() {
	say "Home folder"
	mkdir -p "$HOME"
	rsync -a --backup --backup-dir="$OLD/home" "$R/home/" "$HOME/"
	if [ ! -d "$HOME/.local/share/icons/WhiteSur-dark" ]; then
		local t; t=$(mktemp -d); mkdir -p "$HOME/.local/share/icons"
		if ! { git clone -q --depth 1 https://github.com/vinceliuice/WhiteSur-icon-theme.git "$t/i" &&
			bash "$t/i/install.sh" -d "$HOME/.local/share/icons" -t all >/dev/null 2>&1; }; then
			warn "the WhiteSur icons could not be installed, run 'install.sh home' again"
		fi
		rm -rf "$t"
	fi
	mkdir -p "$HOME/.cache/theme" "$HOME/.local/state" "$HOME/.local/share/mpd/playlists" \
		"$HOME/Music" "$HOME/Videos/Recordings" "$HOME/Pictures/Screenshots" "$HOME/Pictures/wallpapers"
	# some files and links hold a full path
	if [ "$HOME" != /home/tofix ]; then
		local f l
		(cd "$R/home" && grep -rlIZ /home/tofix . || true) | (cd "$HOME" && xargs -0r sed -i "s#/home/tofix#$HOME#g")
		while IFS= read -r -d '' f; do
			l=$(readlink "$R/home/$f"); ln -sfn "$HOME${l#/home/tofix}" "$HOME/${f#./}"
		done < <(cd "$R/home" && find . -type l -lname '/home/tofix/*' -print0)
	fi
	# a plain #222222 wallpaper, until you choose one with set-wallpaper
	if [ ! -s "$HOME/.cache/current_wallpaper" ] && command -v magick >/dev/null; then
		magick -size 1920x1080 xc:'#222222' "$HOME/Pictures/wallpapers/plain.png"
		echo "$HOME/Pictures/wallpapers/plain.png" >"$HOME/.cache/current_wallpaper"
	fi
	# colours of all programs come from the wallpaper
	if command -v magick >/dev/null; then
		THEME_NORELOAD=1 "$B/theme" "$(cat "$HOME/.cache/current_wallpaper")" -f || warn "theme failed, run it again after login"
	else warn "imagemagick is missing: run 'install.sh packages', then 'install.sh home' again for the colours"; fi
	command -v fc-cache >/dev/null && fc-cache -f "$HOME/.local/share/fonts"
	command -v update-desktop-database >/dev/null && update-desktop-database -q "$HOME/.local/share/applications" || true
}

look() {
	say "Cursor, GTK settings, Wine fonts"
	local c=macos-sequoia p list=() run=()
	# Apple's cursors: the AUR package takes them from Apple's own download
	if [ ! -d "$HOME/.local/share/icons/$c/cursors" ] && [ ! -d "/usr/share/icons/$c/cursors" ]; then
		paru -S --needed --noconfirm --skipreview "$c-cursor-theme" </dev/null ||
			warn "the cursor theme failed (paru -S $c-cursor-theme)"
	fi
	if command -v dconf >/dev/null; then
		# without a session bus (plain console) start one for this command
		[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || run=(dbus-run-session --)
		{ cat "$R/look/gsettings.ini"
			# folder colour and accent fit the wallpaper of this machine; a later value wins
			if [ -r "$HOME/.cache/theme/sh" ]; then
				(. "$HOME/.cache/theme/sh"
				[ -d "$HOME/.local/share/icons/$icons" ] || icons=WhiteSur-dark
				printf "[interface]\nicon-theme='%s'\naccent-color='%s'\n" "$icons" "$gaccent")
			fi
		} | GIO_USE_VFS=local "${run[@]}" dconf load /org/gnome/desktop/ || warn "GTK settings (dconf) were not loaded"
		# Notes, Calculator, rnote, Files, Papers
		mkdir -p "$HOME/Documents/Notes"
		sed "s#/home/tofix#$HOME#g" "$R/look/apps.ini" | GIO_USE_VFS=local "${run[@]}" dconf load / || warn "app settings (dconf) were not loaded"
	else warn "dconf is missing: run 'install.sh packages', then 'install.sh look'"; fi
	mapfile -t list <"$R/look/winetricks.txt"
	for p in "${!list[@]}"; do
		if grep -qsx "${list[p]}" "${WINEPREFIX:-$HOME/.wine}/winetricks.log"; then unset "list[p]"; fi
	done
	if [ ${#list[@]} -gt 0 ]; then
		if command -v winetricks >/dev/null; then
			# no Mono/Gecko questions while the Wine folder is made
			WINEDLLOVERRIDES="mscoree=d;mshtml=d" winetricks -q "${list[@]}" </dev/null >/dev/null 2>&1 || warn "Wine fonts failed (winetricks ${list[*]})"
		else warn "winetricks is missing: run 'install.sh packages', then 'install.sh look'"; fi
	fi
}

build() {
	local S=$HOME/.config/src H=$HOME/.config/quickshell/macbar/helper p t
	[ -d "$S/dwl" ] || { echo "Run 'install.sh home' first." >&2; exit 1; }
	mkdir -p "$B/status"
	# put a new program in place by renaming, the running one stays intact
	put() { cp "$1" "$B/.new.$$" && mv "$B/.new.$$" "$B/$2"; }
	if [ ! -e "$HOME/.local/lib/libscenefx-0.5.so" ] || [ -n "${REBUILD:-}" ]; then
		say "scenefx 0.5 with local changes"
		t=$(mktemp -d)
		git clone -q --depth 1 -b 0.5 -c advice.detachedHead=false https://github.com/wlrfx/scenefx "$t/s"
		[ "$(git -C "$t/s" rev-parse HEAD)" = 37ccd723bef49e6891156ffafce8f549f01446cc ] ||
			{ echo "scenefx tag 0.5 is not the expected commit" >&2; exit 1; }
		git -C "$t/s" apply "$S/dwl/scenefx-0.5-local.patch"
		meson setup "$t/s/build" "$t/s" --prefix="$HOME/.local" --libdir=lib -Dexamples=false -Dbuildtype=release
		ninja -C "$t/s/build" install
		rm -rf "$t"
	fi
	say "dwl"
	make -C "$S/dwl" CFLAGS=-O2 dwl; put "$S/dwl/dwl" dwl
	say "st"
	make -C "$S/st" st; put "$S/st/st" st
	tic -sx "$S/st/st.info"
	say "Helpers of the bar"
	# shellcheck disable=SC2046  # several flags on purpose
	cc -O2 -o "$S/dwl-cyclelayout/dwl-cyclelayout" "$S"/dwl-cyclelayout/{main,ipc}.c $(pkg-config --cflags --libs wayland-client)
	put "$S/dwl-cyclelayout/dwl-cyclelayout" dwl-cyclelayout
	make -C "$H"; put "$H/dwl-state" dwl-state; put "$H/iwd-wifi" iwd-wifi; put "$H/paste-key" paste-key; put "$H/screen-power" screen-power
	for p in battery_status cpu_usage gpu_usage ram_usage rec_procs; do
		cc -O2 -o "$B/status/.new" "$B/status/$p.c" -lm; mv "$B/status/.new" "$B/status/$p"
	done
	p=$HOME/.local/share/onlyoffice-calm
	cc -shared -fPIC -O2 -o "$p/.new" "$p/calm.c" -ldl; mv "$p/.new" "$p/calm.so"
}

floorp() {
	say "Floorp"
	local F=$HOME/.floorp P id name x; P=$F/migrated.dev-edition
	if pgrep floorp >/dev/null && [ -z "${FORCE:-}" ]; then warn "Floorp is running: close it, then run 'install.sh floorp'"; return; fi
	mkdir -p "$P/chrome" "$P/extensions"
	if [ ! -e "$F/profiles.ini" ]; then
		printf '%s\n' '[General]' StartWithLastProfile=1 Version=2 '' '[Profile0]' Name=default IsRelative=1 \
			Path=migrated.dev-edition Default=1 '' '[Install614411E63160022F]' Default=migrated.dev-edition Locked=1 >"$F/profiles.ini"
	fi
	rsync -a --backup --backup-dir="$OLD/floorp" "$R"/floorp/*.css "$P/chrome/"
	rsync -a --backup --backup-dir="$OLD/floorp" "$R"/floorp/{user.js,user-overrides.js,updater.sh} "$P/"
	# starting settings for a new profile; one that is in use keeps its own
	if [ ! -e "$P/prefs.js" ]; then cp "$R"/floorp/{prefs,containers,handlers}.js* "$P/"
	else echo "This profile is in use: its toolbar, design and containers stay as they are."; fi
	# own add-on: 30 fps YouTube in Low Power
	[ -e "$P/extensions/yt-fps@local.xpi" ] || cp "$R/home/.local/share/yt-fps/yt-fps@local.xpi" "$P/extensions/"
	while IFS=$'\t' read -r id name; do
		x=$P/extensions/$id.xpi
		[ -e "$x" ] && continue
		if [ -f "$R/floorp/$id.xpi" ]; then cp "$R/floorp/$id.xpi" "$x"; continue; fi
		# %-encode the id: it holds {}, @
		if curl -fsL -m 60 -o "$x.part" "https://addons.mozilla.org/firefox/downloads/latest/$(jq -rn --arg i "$id" '$i|@uri')/latest.xpi"; then mv "$x.part" "$x"
		else rm -f "$x.part"; warn "Floorp extension not on addons.mozilla.org: $name"; fi
	done <"$R/floorp/extensions.txt"
	echo "At its first start Floorp asks whether to switch on the new extensions."
}

system() {
	say "System files"
	local sets=(common) s f to mode
	if t480 || [ -n "${FORCE_T480:-}" ]; then sets+=(t480); else echo "Not a ThinkPad T480: its power, fan and driver files are left out."; fi
	for s in "${sets[@]}"; do
		while IFS= read -r -d '' f; do
			f=${f#.}; to=$DESTROOT$f
			if [ -L "$R/system/$s$f" ]; then root mkdir -p "$(dirname "$to")"; root cp -Pf --remove-destination "$R/system/$s$f" "$to"; continue; fi
			root cmp -s "$R/system/$s$f" "$to" && continue
			if root test -e "$to"; then root mkdir -p "$OLD/system$(dirname "$f")"; root cp -p "$to" "$OLD/system$f"; fi
			mode=644; [ -x "$R/system/$s$f" ] && mode=755
			if [ -n "$DESTROOT" ]; then install -D -m "$mode" "$R/system/$s$f" "$to"
			else root install -D -o root -g root -m "$mode" "$R/system/$s$f" "$to"; fi
			echo "  $f"
		done < <(cd "$R/system/$s" && find . \( -type f -o -type l \) -print0)
	done
	# files that name the user or need this processor
	if [ "$ME" != tofix ]; then root sed -i "s/\btofix\b/$ME/g" "$DESTROOT/etc/doas.conf"; fi
	if ! grep -q GenuineIntel /proc/cpuinfo; then root sed -i -E '/^(LIBVA_DRIVER_NAME|ANV_VIDEO_DECODE)=/d' "$DESTROOT/etc/environment"; fi
	[ -n "$DESTROOT" ] || root udevadm control --reload
}

services() {
	say "Services, groups, login shell"
	local u g
	while read -r u; do
		case $u in throttled.service|thinkfan*) t480 || continue ;; greetd.service) continue ;; esac   # greetd: step "login"
		root systemctl enable "$u" || warn "service $u was not switched on"
	done <"$R/packages/services-enabled.txt"
	# Wi-Fi belongs to iwd here, NetworkManager would fight over it
	if systemctl is-enabled -q NetworkManager.service 2>/dev/null; then
		root systemctl disable NetworkManager.service
		warn "NetworkManager is off from the next start: Wi-Fi is handled by iwd (the bar, or 'iwctl')"
	fi
	while read -r u; do root systemctl mask "$u" || warn "service $u was not masked"; done <"$R/packages/services-masked.txt"
	root ln -sf /run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
	root ufw --force enable || warn "firewall was not switched on (ufw enable)"
	for g in wheel docker libvirt kvm wireshark tss; do
		if getent group "$g" >/dev/null; then root usermod -aG "$g" "$ME"; fi
	done
	[ "$(getent passwd "$ME" | cut -d: -f7)" = /usr/bin/zsh ] || root chsh -s /usr/bin/zsh "$ME"
}

login() {
	say "Login screen"
	command -v greetd >/dev/null && command -v cage >/dev/null || { warn "greetd or cage is missing: run 'install.sh packages', then 'install.sh login'"; return 0; }
	"$B/login-screen" install && "$B/login-screen" on || warn "the login screen was not switched on, tty1 keeps the text login"
}

[ "$(id -u)" != 0 ] || { echo "Run this as your normal user; it asks for root when needed." >&2; exit 1; }
case ${1:-} in
all) for s in repos packages home look build floorp system services login; do "$s"; done ;;
repos|packages|home|look|build|floorp|system|services|login) "$1" ;;
*) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//p}' "$0"; exit 2 ;;
esac
if [ ${#FAILED[@]} -gt 0 ]; then
	printf '\n\033[1;33mLook at these by hand:\033[0m\n'; printf '  - %s\n' "${FAILED[@]}"
fi
[ "$1" != all ] || printf '\nDone. Restart, then log in on tty1: the desktop starts by itself.\n'
