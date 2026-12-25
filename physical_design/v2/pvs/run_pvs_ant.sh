#!/bin/bash
#=============================================================================
# run_pvs_ant.sh - PVS process-antenna check with the gpdk045 deck (S5h)
#   usage: RUN_TAG=p3p4_u60_mvt [GDS=<file>] [DIODE=cont] bash physical_design/v2/pvs/run_pvs_ant.sh
#   deck : $GPDK/pvs/pvlAnt.rul copied, CELLNAME -> sa_top / GDS
#   DIODE=cont (L-41): metal1_with_diode = Metal1 touching a diffusion contact.
#          The PDK deck takes any Metal1 that only overlaps >= 2 diffusion
#          shapes (or one >= 0.1 um2), so the CK input pin of SDFFQX1* counts
#          as a diode, is removed, and its gate drops out of the ratio.
#   out  : physical_design/v2_runs/<RUN_TAG>/pvs/ant/ (PDK deck) or pvs/ant_cont/
#=============================================================================
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=${PROJ_ROOT:-$HOME/projects/systolic_array_int8}
source $P/flow_config.sh >/dev/null 2>&1
: "${RUN_TAG:?RUN_TAG not set}"
D=$P/physical_design/v2_runs/$RUN_TAG
GDS=${GDS:-$D/results/sa_top_final.gds}
W=$D/pvs/ant${DIODE:+_$DIODE}; rm -rf $W; mkdir -p $W; cd $W || exit 1
sed -e "s#\"CELLNAME.gds\"#\"$GDS\"#; s#\"CELLNAME\"#\"sa_top\"#; s#\"CELLNAME.db\"#\"sa_top.ant.db\"#" $GPDK/pvs/pvlAnt.rul > pvlAnt.rul
# the deck only defines CHECK_CONT_ANT_3 (first run: 1 rule check): enable
# every CHECK_* switch used by an #ifdef (poly, metal1..11, via1..10 rules)
for d in $(grep -oE '^#ifdef CHECK_[A-Z0-9_]+' pvlAnt.rul | awk '{print $2}' | sort -u); do
    grep -q "^#DEFINE $d\$" pvlAnt.rul || sed -i "1i #DEFINE $d" pvlAnt.rul
done
if [ "$DIODE" = cont ]; then
    sed -i -e 's#^select -interact metal1_conn diff_diode -gt 1 L90713;#select -interact metal1_conn cont_diode L90713;#' \
           -e 's#^select -interact metal1_conn L28904 L77036;#select -interact metal1_conn cont_diode L77036;#' pvlAnt.rul
    echo "ANT_DIODE_CONT lines=$(grep -c 'metal1_conn cont_diode' pvlAnt.rul)"
fi
echo "ANT_SWITCHES $(grep -c '^#DEFINE CHECK_' pvlAnt.rul)"
grep -nE 'layout_path|layout_primary|results_db' pvlAnt.rul | head
t0=$(date +%s)
pvs -drc -dp 4 -top_cell sa_top -gds "$GDS" pvlAnt.rul </dev/null > pvs_ant.log 2>&1; rc=$?
echo "PVS_ANT rc=$rc $(( $(date +%s)-t0 )) s dir=$W"
grep '^RULECHECK' result.sum | grep -v 'Total Result      0 '
grep -E 'Total DRC Results|Total DRC RuleChecks' result.sum
# error points (um) -> ant_pts.txt, input of 06v_viafix.tcl (L-41)
awk 'NF==1 && $1 ~ /^ANT\./ {r=$1; next} r!="" && /^p / {getline; printf "%s %.3f %.3f\n", r, $1/2000, $2/2000}' sa_top.ant.db > ant_pts.txt
echo "ANT_POINTS $(wc -l < ant_pts.txt)"
