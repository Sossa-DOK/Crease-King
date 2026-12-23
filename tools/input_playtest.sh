#!/bin/bash
# Runs the input-driven playtest (tools/input_playtest.tscn) over a matrix of setups and prints one line each.
#   tools/input_playtest.sh            (about a minute)
cd "$(dirname "$0")/.."
fails=0
for cfg in "BATFIRST=0 SEED=1" "BATFIRST=1 SEED=2" "BATFIRST=0 SEED=3 OVERS=3" "BATFIRST=1 SEED=4 OVERS=3" \
		"BATFIRST=1 SIMCPU=1 SEED=5" "BATFIRST=0 SIMCPU=1 SEED=6" "BATFIRST=0 AUTORUN=1 SEED=7"; do
	out=$(env $cfg timeout 300 godot --headless --fixed-fps 30 --path . res://tools/input_playtest.tscn 2>&1 \
		| grep -E "PLAYTEST (PASS|FAIL|FAILED|result)|SCRIPT ERROR" | tr '\n' ' ')
	echo "$cfg: $out"
	case "$out" in *"PLAYTEST PASS"*) ;; *) fails=$((fails + 1)) ;; esac
done
echo "input playtest configs failed: $fails"
exit $fails
