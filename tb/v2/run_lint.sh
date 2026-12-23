#!/bin/bash
#=============================================================================
# run_lint.sh - RTL lint of sa_top v2 with two compilers (gate G1)
#
#   usage: bash tb/v2/run_lint.sh
#   output: tb/v2/lint/ (xrun.log, vcs.log)
# Spyglass lint/lint_rtl runs from spyglass/run_spyglass.sh.
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
W=$SCRIPT_DIR/lint
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1
grep -v -E '^[[:space:]]*(#|$)' "$PROJ_ROOT/rtl/filelist_v2.f" | sed "s#^#$PROJ_ROOT/#" > files.f

xrun -q -elaborate -top sa_top -f files.f -l xrun.log </dev/null > /dev/null 2>&1
echo "xrun  rc=$?  errors=$(grep -c '\*E,' xrun.log)  warnings=$(grep -c '\*W,' xrun.log)"
grep -h '\*[EW],' xrun.log | head -20

vcs -full64 -sverilog +lint=all,noVCDE -top sa_top -f files.f -l vcs.log </dev/null > /dev/null 2>&1
echo "vcs   rc=$?  lint/warning/error messages (kernel warning excluded):"
grep -hE '^(Lint|Warning|Error)-\[' vcs.log | grep -v LINX_KRNL | sort | uniq -c
