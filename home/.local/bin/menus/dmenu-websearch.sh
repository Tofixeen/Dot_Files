#!/bin/sh
query=$(echo "" | dmenu -p "Search Web:")
[ -n "$query" ] && xdg-open "https://duckduckgo.com/?q=$(echo "$query" | sed 's/ /+/g')" &
