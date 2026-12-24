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

# desktop, terminal programs
for d in quickshell systemd zsh nvim tmux foot mako rofi satty inkpane mpv rmpc mpd \
	spotifyd sioyek superfile btop htop kanshi fontconfig lazygit paru \
	xdg-desktop-portal xdg-desktop-portal-wlr xsettingsd qt5ct qt6ct gtk-3.0 gtk-4.0 \
	easyeffects featherpad flameshot libfm pcmanfm; do
	dir ".config/$d" "${junk[@]}" --exclude=.zcompdump --exclude=bookmarks \
		--exclude=helper/dwl-state --exclude=helper/iwd-wifi
done
for f in mimeapps.list electron-flags.conf electron42-flags.conf electron43-flags.conf ncspot/config.toml \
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
for f in userapp-Floorp-0HG6T3 cambridge matlab nvim opentabletdriver r xgps xgpsspeed zathura; do cp1 ".local/share/applications/$f.desktop"; done
# own browser extension (Floorp, Falkon)
dir notaty --exclude=node_modules --exclude=.git

# sources with local changes; the upstream .gitignore goes too, it would hide config.h
for s in dwl st dwl-cyclelayout; do
	dir ".config/src/$s" "${junk[@]}" --exclude=.gitignore --exclude=.gitea --exclude=bench \
		--exclude='*-protocol.[ch]' --exclude="/$s"
done

# scripts; compiled programs are built by install.sh
for d in session look menus bar bluetooth multimedia apps dev; do dir ".local/bin/$d"; done
dir .local/bin/status --exclude={battery_status,cpu_usage,gpu_usage,ram_usage,rec_procs}
find "$D/.local/bin" -maxdepth 1 \( -type l -o -type f \) -delete
for p in "$HOME"/.local/bin/*; do
	n=${p##*/}
	if [ -L "$p" ]; then case $(readlink "$p") in /*) ;; *) cp1 ".local/bin/$n" ;; esac; fi
done

dir .local/share/yt-fps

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
	/etc/xdg/reflector/reflector.conf /etc/zsh/zshenv
sys t480 /etc/{tlp,throttled,thinkfan}.conf /etc/tlp.d/01-power.conf /etc/lact/config.yaml \
	/etc/X11/xorg.conf /etc/X11/xorg.conf.d/20-intel.conf \
	/etc/systemd/system/{deep-idle,rapl-cap,powertop,powertop-autotune}.service \
	/etc/systemd/system/deep-idle.service.d/hibernate.conf /etc/udev/rules.d/*.rules \
	/etc/modprobe.d/{audio-powersave,bbswitch,blacklist,cpufreq_stats,i915,iwlwifi_powersave,msr,nobluetooth,t480-extreme-blacklist,thinkfan}.conf \
	/etc/sysctl.d/99-zen-t480.conf /usr/local/bin/{deep-idle,rapl-cap,power-saver,charge-mode}
sys reference /etc/{fstab,mkinitcpio.conf}
sed -E 's/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}/UUID/g' /proc/cmdline >"$R/system/reference/kernel-cmdline"
for c in root home; do doas -n cat "/etc/snapper/configs/$c" >"$R/system/reference/snapper-$c" ||
	{ rm -f "$R/system/reference/snapper-$c"; echo "sync: snapper config $c needs root, skipped" >&2; }; done

# what is installed: chosen packages, plus optional ones nothing strictly requires (e.g. imagemagick)
P=$R/packages; mkdir -p "$P"; export LC_ALL=C
# the last ones: several packages could fill the same need, name the one used here
{ pacman -Qqen; pacman -Qqdttn
	pacman -Qq intel-compute-runtime zlib-ng-compat lib32-zlib-ng-compat vulkan-intel lib32-vulkan-intel jdk-openjdk nodejs-lts-krypton qt6-multimedia-ffmpeg 2>/dev/null || true; } | sort -u >"$P/pacman.txt"
{ pacman -Qqem; pacman -Qqdttm || true; } | sort -u >"$P/aur.txt"
code --list-extensions 2>/dev/null | sort >"$P/code-extensions.txt" || true
pipx list --short 2>/dev/null | cut -d' ' -f1 >"$P/pipx.txt" || true
# services switched on or off by hand (state differs from the preset)
systemctl list-unit-files --state=enabled --no-legend | awk '$3 == "disabled" {print $1}' | sort >"$P/services-enabled.txt"
systemctl list-unit-files --state=masked --no-legend | awk '{print $1}' | grep -v '^dbus-org' | sort >"$P/services-masked.txt"

# last guard before a commit: no logins, and not your own mail address
me=$(git config --global user.email || true)
if [ -n "$me" ] && grep -rIlF --exclude-dir=.git "$me" "$R"; then
	echo "STOP: the files above contain your mail address." >&2; exit 1
fi
if grep -rIlE --exclude-dir=.git --exclude=sync.sh 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30}|sk-ant-[A-Za-z0-9]|"password": *"[^"]+"|saved_credentials|"RestoreToken"' "$R"; then
	echo "STOP: the files above look like they hold a login. Do not commit them." >&2; exit 1
fi
echo "Synced. Next: cd $R && git status"
