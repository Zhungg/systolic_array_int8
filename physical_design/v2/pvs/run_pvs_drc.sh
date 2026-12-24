#!/bin/bash
#=============================================================================
# run_pvs_drc.sh - PVS DRC on a v2 GDS with the gpdk045 deck (S5h)
#   usage: RUN_TAG=p3p4_u60_mvt [TAG=prefill] [GDS=<file>] bash physical_design/v2/pvs/run_pvs_drc.sh
#   deck : $GPDK/pvs/pvlDRC.rul copied, CELLNAME -> sa_top / GDS, and
#          "//#define CHECK_DENSITY" enabled (density off in v1 S0)
#   out  : physical_design/v2_runs/<RUN_TAG>/pvs/drc_<TAG>/
#=============================================================================
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=${PROJ_ROOT:-$HOME/projects/systolic_array_int8}
source $P/flow_config.sh >/dev/null 2>&1
: "${RUN_TAG:?RUN_TAG not set}"
TAG=${TAG:-prefill}
D=$P/physical_design/v2_runs/$RUN_TAG
GDS=${GDS:-$D/results/sa_top_final.gds}
W=$D/pvs/drc_$TAG; rm -rf $W; mkdir -p $W; cd $W || exit 1
sed -e "s#\"CELLNAME.gds\"#\"$GDS\"#; s#\"CELLNAME\"#\"sa_top\"#; s#\"CELLNAME.db\"#\"sa_top.drc.db\"#" \
    -e 's#^//\#define CHECK_DENSITY#\#define CHECK_DENSITY#' $GPDK/pvs/pvlDRC.rul > pvlDRC.rul
grep -nE 'layout_path|layout_primary|results_db|^#define' pvlDRC.rul | head
t0=$(date +%s)
pvs -drc -dp 4 -top_cell sa_top -gds "$GDS" pvlDRC.rul </dev/null > pvs_drc.log 2>&1; rc=$?
echo "PVS_DRC rc=$rc $(( $(date +%s)-t0 )) s dir=$W"
# error points of the stacked-via rules (input of 06v_viafix.tcl, L-38), in um
awk 'NF==1 && $1 ~ /^[A-Za-z]/ {r=$1; next} r ~ /^VIAk\.X\.3_VIAk\.X\.4/ && /^p / {getline; printf "%s %.3f %.3f\n", r, $1/2000, $2/2000}' \
    sa_top.drc.db > viastack_pts.txt
echo "VIASTACK_POINTS $(wc -l < viastack_pts.txt)"
grep '^RULECHECK' result.sum | grep -v 'Total Result      0 '
grep 'Total DRC Results' result.sum
