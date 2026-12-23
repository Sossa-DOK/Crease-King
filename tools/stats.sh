#!/bin/bash
# Stats harness: tools/stats.sh --matches=10 --overs=20 [--human-sim=bat|bowl|both] [--difficulty=0..2]
cd "$(dirname "$0")/.."
timeout 900 godot --headless --fixed-fps 30 --path . -- --autotest --stats "$@" 2>&1 \
	| grep -E "^(====|runs|avg|ball|wides|dism|shot|by shot|home|away|wins)|SCRIPT ERROR|TIMEOUT" | head -40
