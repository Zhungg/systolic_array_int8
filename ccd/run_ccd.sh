#!/bin/bash
#=============================================================================
# run_ccd.sh - Conformal Constraint Designer structural CDC on sa_top v2 RTL
#              (gate G4, fallback for SpyGlass without the Advanced_CDC feature)
#
#   usage: bash ccd/run_ccd.sh
#   output: ccd/work/ (ccd.log, cdc_fail.rpt, cdc_all.rpt, clocks.rpt)
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
W=$SCRIPT_DIR/work
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1
files=$(grep -v -E '^[[:space:]]*(#|$)' "$PROJ_ROOT/rtl/filelist_v2.f" | sed "s#^#$PROJ_ROOT/#" | tr '\n' ' ')
cat > cdc.do <<DO
set log file ccd_session.log -replace
read design $files -verilog2k -root sa_top
read sdc $SCRIPT_DIR/sa_top_cdc.sdc
set system mode verify
report clock groups > clocks.rpt
report clock -all >> clocks.rpt
commit clock
add rule set -file ccd_default_cdc_ruleset.tcl
run rule check cdc_def_rs
report rule check cdc_def_rs -verbose -status fail > cdc_fail.rpt
report rule check cdc_def_rs -verbose > cdc_all.rpt
report rule check cdc_def_rs > cdc_summary.rpt
exit -force
DO
ccd -nogui -dofile cdc.do </dev/null > ccd.log 2>&1
echo "ccd rc=$?"
grep -E '^// (Error|Warning)' ccd.log | sort | uniq -c | head -20
cat cdc_summary.rpt 2>/dev/null | head -60
