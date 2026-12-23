#!/bin/bash
# Quick parse check: imports the project headless and lists script errors (no output = clean).
#   tools/check.sh                 GODOT=/path/to/godot tools/check.sh
# For the full test suite use tools/run_all_tests.sh.
cd "$(dirname "$0")/.."
timeout 120 "${GODOT:-godot}" --headless --path . --import 2>&1 \
	| grep -vE 'mesh_storage\.h|Parameter "m" is null' \
	| grep -E "SCRIPT ERROR|Parse Error|ERROR" -A1 | grep -v "^--$" | sort -u | head -40
