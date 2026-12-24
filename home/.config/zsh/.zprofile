# ~/.config/zsh/.zprofile
set -o vi
# Ensure user PATH is available
export PATH="$HOME/.local/bin:$HOME/.local/bin/undo:$PATH"

# Automatically launch dwl on tty1 if no graphical session is active
if [[ -z "$DISPLAY" && -z "$WAYLAND_DISPLAY" && $(tty) == /dev/tty1 ]]; then
    exec startdwl
fi
