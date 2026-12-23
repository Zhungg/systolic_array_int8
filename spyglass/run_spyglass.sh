#!/bin/bash
#=============================================================================
# run_spyglass.sh - SpyGlass lint / CDC / RDC on sa_top v2 RTL (gates G1, G4)
#
#   usage: bash spyglass/run_spyglass.sh            (all goals below)
#          GOALS="cdc/cdc_verify_struct" bash spyglass/run_spyglass.sh
#   output: spyglass/work/ (project, reports under sa_top/sa_top/<goal>/)
# Methodology: GuideWare latest, block/rtl_handoff.
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
GOALS=${GOALS:-"lint/lint_rtl cdc/cdc_setup_check cdc/clock_reset_integrity cdc/cdc_verify_struct cdc/cdc_verify rdc/rdc_verify_struct"}
W=$SCRIPT_DIR/work
rm -rf "$W"; mkdir -p "$W"; cd "$W" || exit 1

{
    echo "set_option projectwdir $W"
    grep -v -E '^[[:space:]]*(#|$)' "$PROJ_ROOT/rtl/filelist_v2.f" | sed "s#^#read_file -type verilog $PROJ_ROOT/#"
    echo "read_file -type sgdc $SCRIPT_DIR/sa_top.sgdc"
    [ -f "$SCRIPT_DIR/sa_top_waiver.awl" ] && echo "read_file -type awl $SCRIPT_DIR/sa_top_waiver.awl"
    echo "set_option top sa_top"
    echo "set_option language_mode verilog"
    echo "set_option enableSV09 yes"
    echo "set_option active_methodology \$SPYGLASS_HOME/GuideWare/latest/block/rtl_handoff"
} > sa_top.prj

for g in $GOALS; do
    tag=${g//\//_}
    spyglass -project sa_top.prj -batch -goals "$g" </dev/null > "sg_$tag.log" 2>&1
    echo "$g rc=$? : $(grep -m1 -E 'Goal .* (completed|failed)|Total' "sg_$tag.log")"
done
