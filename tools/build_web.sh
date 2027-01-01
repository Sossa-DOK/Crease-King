#!/bin/bash
# Builds the browser version into build/web/ (open it through a web server, not as a file://).
#
#   GODOT=/path/to/Godot_v4.8 tools/build_web.sh
#   python3 -m http.server -d build/web 8000     # then open http://localhost:8000
#
# Needs the web export templates for that Godot version (Editor > Manage Export Templates). Use Godot 4.8 or
# newer: older versions restart looping music from the top, with a gap, in the browser.
set -euo pipefail

GODOT_BIN="${GODOT:-godot}"
cd "$(dirname "$0")/.."
rm -rf baked build/web
mkdir -p build/web

"$GODOT_BIN" --headless --path . --import
# The browser build has no worker threads, so its audio is made here instead of at startup.
"$GODOT_BIN" --headless --path . res://tools/bake_audio.tscn
"$GODOT_BIN" --headless --path . --export-release Web build/web/index.html
# For "Add to Home Screen" on a phone: opens full screen, sideways, with the game's icon.
cp web/manifest.webmanifest icon.svg build/web/

# Godot can report an export problem and still exit 0, so check the files are there.
for f in index.html index.js index.wasm index.pck manifest.webmanifest; do
	[ -s "build/web/$f" ] || { echo "Web export failed: build/web/$f is missing"; exit 1; }
done
echo "Web build ready in build/web"
