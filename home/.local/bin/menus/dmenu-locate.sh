#!/bin/sh
# Find a file in the home folder: Spotlight's file section, or rofi when the bar is not running.
qs -c macbar ipc call bar spotlight files >/dev/null 2>&1 && exit
file=$(fd . "$HOME" | "$HOME/.local/bin/dmenu" -i -l 15 -p "Find:")
[ -n "$file" ] && xdg-open "$file" &
