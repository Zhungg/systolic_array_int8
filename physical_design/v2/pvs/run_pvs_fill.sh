#!/bin/bash
#=============================================================================
# run_pvs_fill.sh - metal fill with the gpdk045 PVS fill deck (S5h)
#   usage: RUN_TAG=p3p4_u60_mvt [GDS=<file>] bash physical_design/v2/pvs/run_pvs_fill.sh
#   deck : $GPDK/pvs/pvlFILL.rul copied; the fill region layer prBoundary is
#          read from GDS 99/0 in the deck, Innovus writes DIEAREA on 235/0
#          (streamOut_gpdk045_assura_lvs.map), so 99 -> 235 in the copy
#   out  : physical_design/v2_runs/<RUN_TAG>/pvs/fill/fill.gds
#          (fill shapes on datatype 1 of Metal1..Metal11)
#=============================================================================
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=${PROJ_ROOT:-$HOME/projects/systolic_array_int8}
source $P/flow_config.sh >/dev/null 2>&1
: "${RUN_TAG:?RUN_TAG not set}"
D=$P/physical_design/v2_runs/$RUN_TAG
GDS=${GDS:-$D/results/sa_top_final.gds}
W=$D/pvs/fill; rm -rf $W; mkdir -p $W; cd $W || exit 1
sed -e 's#^layer_map 99 -datatype 0 1099;#layer_map 235 -datatype 0 1099;#' $GPDK/pvs/pvlFILL.rul > pvlFILL.rul
grep -nE '^layer_map 235|^results_db' pvlFILL.rul
t0=$(date +%s)
pvs -drc -dp 4 -top_cell sa_top -gds "$GDS" pvlFILL.rul </dev/null > pvs_fill.log 2>&1; rc=$?
echo "PVS_FILL rc=$rc $(( $(date +%s)-t0 )) s dir=$W"
ls -la $W/fill.gds 2>/dev/null
