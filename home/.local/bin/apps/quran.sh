#!/bin/sh
# Play the whole Quran (surahs 1-114, Mishary Alafasy) one after another
if command -v mpv >/dev/null 2>&1; then
    st -e mpv --no-video --prefetch-playlist=yes \
        $(seq -f 'https://server8.mp3quran.net/afs/%03g.mp3' 1 114) &
else
    floorp "https://quran.com" &
fi
