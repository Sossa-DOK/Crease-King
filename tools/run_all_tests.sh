#!/bin/bash
# Runs the whole headless test suite and prints a PASS/FAIL summary. Exit code = number of failed tests.
#
#   tools/run_all_tests.sh                    # uses `godot` on PATH (about 4-6 minutes)
#   tools/run_all_tests.sh --quick            # skips the long input playtest matrix and 20-over autotest
#   tools/run_all_tests.sh --fresh            # copies the project to a temp folder without .godot/ and
#                                             # *.import, imports it, then runs the suite on the copy
#                                             # with an empty user folder (first-run settings, no saves)
#   GODOT=/path/to/Godot_v4.x tools/run_all_tests.sh --fresh   # check another Godot version
#   tools/run_all_tests.sh --keep-logs        # keep the per-test logs (printed path at the end)
#
# A test passes when its own pass line is printed AND its output has no "SCRIPT ERROR" / "Parse Error" /
# "Failed to load" lines. The headless dummy renderer's `Parameter "m" is null ... mesh_storage.h` spam is
# filtered out. Other engine ERROR lines are counted and shown as a note, but don't fail a test.
# Tests run one after another (some of them back up and restore the real World Cup save / settings).

GODOT_BIN="${GODOT:-godot}"
QUICK=0
FRESH=0
KEEP=0
for a in "$@"; do
	case "$a" in
		--quick) QUICK=1 ;;
		--fresh) FRESH=1 ;;
		--keep-logs) KEEP=1 ;;
		--godot=*) GODOT_BIN="${a#--godot=}" ;;
		-h|--help) sed -n '2,15p' "$0"; exit 0 ;;
		*) echo "unknown option: $a"; exit 2 ;;
	esac
done

if ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot binary not found: $GODOT_BIN (set GODOT=/path/to/godot or use --godot=...)"
	exit 2
fi
GODOT_BIN="$(command -v "$GODOT_BIN")"

SRC="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="$(mktemp -d /tmp/ck_tests_XXXXXX)"
# A `godot` shim first on PATH so helper scripts that call plain `godot` (input_playtest.sh) use the same binary.
mkdir -p "$LOGDIR/bin"
ln -s "$GODOT_BIN" "$LOGDIR/bin/godot"
export PATH="$LOGDIR/bin:$PATH"

NOISE='mesh_storage\.h|Parameter "m" is null|^[[:space:]]*at: |^$|^Godot Engine v'
ERRPAT='SCRIPT ERROR|Parse Error|Failed to load|Failed loading|Can.t open|Invalid call|Cannot call'

PROJ="$SRC"
if [ $FRESH -eq 1 ]; then
	PROJ="$LOGDIR/project"
	mkdir -p "$PROJ"
	(cd "$SRC" && tar --exclude=./.godot --exclude=./.git --exclude='*.import' -cf - .) | (cd "$PROJ" && tar xf -)
	# Fresh mode also uses an empty user folder (settings, World Cup save, editor config), like a first run,
	# so it can't clash with another run of the suite or with your own saves.
	export XDG_DATA_HOME="$LOGDIR/xdg/data" XDG_CONFIG_HOME="$LOGDIR/xdg/config" XDG_CACHE_HOME="$LOGDIR/xdg/cache"
	mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
fi
cd "$PROJ" || exit 2

echo "Crease Kings test suite"
echo "  godot:   $GODOT_BIN ($("$GODOT_BIN" --version 2>/dev/null | head -1))"
echo "  project: $PROJ$([ $FRESH -eq 1 ] && echo '  (fresh copy, no .godot)')"
echo "  logs:    $LOGDIR"
echo

PASSED=()
FAILED=()

# run_test NAME TIMEOUT PASS_REGEX -- command...
run_test() {
	local name="$1" tmo="$2" pass="$3"
	shift 4
	local log="$LOGDIR/$(echo "$name" | tr ' /=' '___').log"
	local t0=$SECONDS
	timeout "$tmo" "$@" >"$log.raw" 2>&1
	local rc=$?
	grep -vE "$NOISE" "$log.raw" >"$log"
	rm -f "$log.raw"
	local dt=$((SECONDS - t0))
	local errs other note=""
	errs=$(grep -cE "$ERRPAT" "$log")
	other=$(grep -E "^(ERROR|WARNING|USER ERROR)" "$log" | grep -vcE "$ERRPAT")
	[ "$other" -gt 0 ] && note="  ($other other engine ERROR/WARNING lines - see log)"
	if [ $rc -eq 124 ]; then
		FAILED+=("$name")
		printf "FAIL  %-34s timed out after %ss\n" "$name" "$tmo"
	elif [ "$errs" -gt 0 ]; then
		FAILED+=("$name")
		printf "FAIL  %-34s %s script error line(s), %ss\n" "$name" "$errs" "$dt"
		grep -E "$ERRPAT" "$log" | sort | uniq -c | head -5 | sed 's/^/        /'
	elif [ "$pass" = "__NOERR__" ] && [ $rc -eq 0 ]; then
		PASSED+=("$name")
		printf "PASS  %-34s %3ss  exit 0, no script errors%s\n" "$name" "$dt" "$note"
	elif [ "$pass" != "__NOERR__" ] && grep -qE "$pass" "$log"; then
		PASSED+=("$name")
		printf "PASS  %-34s %3ss  %s%s\n" "$name" "$dt" "$(grep -E "$pass" "$log" | tail -1 | cut -c1-90)" "$note"
	else
		FAILED+=("$name")
		printf "FAIL  %-34s no pass line (exit %s), %ss\n" "$name" "$rc" "$dt"
		tail -6 "$log" | sed 's/^/        /'
	fi
}

G="$GODOT_BIN"
if [ $FRESH -eq 1 ]; then
	# Passes when the import exits cleanly with no script errors (the import prints no fixed pass line).
	run_test "import (fresh copy)" 300 '__NOERR__' -- "$G" --headless --path . --import
else
	# Make sure the import cache exists (quick no-op when it's already up to date).
	"$G" --headless --path . --import >/dev/null 2>&1
fi

run_test "load_all" 240 'load_all done, failures: 0' -- "$G" --headless --path . res://tools/load_all.tscn
run_test "autotest 5 overs" 240 '^AUTOTEST RESULT: ' -- "$G" --headless --fixed-fps 30 --path . -- --autotest --overs=5
[ $QUICK -eq 0 ] && run_test "autotest 20 overs" 400 '^AUTOTEST RESULT: ' -- "$G" --headless --fixed-fps 30 --path . -- --autotest --overs=20
run_test "autotest --wc 5 overs" 240 '^AUTOTEST RESULT: ' -- "$G" --headless --fixed-fps 30 --path . -- --autotest --overs=5 --wc
run_test "wc_test" 400 '^WC TEST PASSED' -- "$G" --headless --path . res://tools/wc_test.tscn
run_test "sim_test" 300 '^SIM TEST PASSED' -- "$G" --headless --path . res://tools/sim_test.tscn
run_test "left_hand_test" 300 '^LEFT HAND TEST PASSED' -- "$G" --headless --path . res://tools/left_hand_test.tscn
run_test "bowling_test" 300 '^BOWLING TEST PASSED' -- "$G" --headless --path . res://tools/bowling_test.tscn
run_test "batting_feel_test" 300 '^BATTING FEEL TEST PASSED' -- "$G" --headless --path . res://tools/batting_feel_test.tscn
run_test "touch_test" 300 '^TOUCH TEST PASSED' -- "$G" --headless --path . res://tools/touch_test.tscn
run_test "nav_test" 400 'NAV TEST PASS' -- "$G" --headless --fixed-fps 30 --path . res://scenes/nav_test.tscn
for side in 0 1 -1; do
	for mid in "" delivery play; do
		label="integ_sim SIDE=$side${mid:+ MID=$mid}"
		run_test "$label" 300 'SIMTEST exit: .* fails=0$' -- env SIDE=$side ${mid:+MID=$mid} \
			"$G" --headless --fixed-fps 30 --path . res://tools/integ_sim_test.tscn
	done
done
if [ $QUICK -eq 0 ]; then
	run_test "input_playtest.sh (7 setups)" 1500 'input playtest configs failed: 0' -- bash tools/input_playtest.sh
else
	run_test "input_playtest (1 setup)" 300 'PLAYTEST PASS' -- env BATFIRST=0 SEED=1 OVERS=2 \
		"$G" --headless --fixed-fps 30 --path . res://tools/input_playtest.tscn
fi

echo
echo "Summary: ${#PASSED[@]} passed, ${#FAILED[@]} failed"
if [ ${#FAILED[@]} -gt 0 ]; then
	for f in "${FAILED[@]}"; do [ -n "$f" ] && echo "  failed: $f"; done
	echo "Logs kept in $LOGDIR"
	echo "RESULT: FAIL"
else
	echo "RESULT: PASS"
	if [ $KEEP -eq 1 ]; then echo "Logs kept in $LOGDIR"; else rm -rf "$LOGDIR"; fi
fi
exit ${#FAILED[@]}
