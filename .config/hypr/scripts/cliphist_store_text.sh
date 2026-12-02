#!/bin/sh
# Text half of the cliphist watchers (run via `wl-paste --type text --watch`).
# Skips copies that also offer an image (e.g. "Copy image" in a browser also
# offers the <img> URL as text): the image watcher stores those, so only one
# entry lands in history.
if wl-paste --list-types 2>/dev/null | grep -q '^image/'; then
    cat > /dev/null   # drain the text wl-paste is piping in
else
    cliphist store
fi
