#!/bin/bash
#=============================================================================
# run_pvs_lvs.sh - PVS LVS of the v2 layout (S5h), recipe of v1 S0 extended
# to three Vt libraries:
#   - schematic: gsclib045 + _lvt + _hvt CDL, plus the PG netlist with only
#     module sa_top kept (L-09: std-cell stubs in the netlist override CDL)
#   - flat compare, no -automatch (L-10)
#   - lvs_delete_cell FILL* (L-11: empty filler subckts), FILL1LVT/HVT too (L-44)
#   usage: RUN_TAG=p3p4_u60_mvt [GDS=<file>] bash physical_design/v2/pvs/run_pvs_lvs.sh
#   out  : physical_design/v2_runs/<RUN_TAG>/pvs/lvs/
#=============================================================================
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=${PROJ_ROOT:-$HOME/projects/systolic_array_int8}
source $P/flow_config.sh >/dev/null 2>&1
: "${RUN_TAG:?RUN_TAG not set}"
D=$P/physical_design/v2_runs/$RUN_TAG
GDS=${GDS:-$D/results/sa_top_final.gds}
W=$D/pvs/lvs; rm -rf $W; mkdir -p $W; cd $W || exit 1
GSC=$(dirname "$(dirname "$STD_GDS")")
CDLS="$STD_CDL $(dirname $GSC)/gsclib045_lvt/cdl/gsclib045_lvt.cdl $(dirname $GSC)/gsclib045_hvt/cdl/gsclib045_hvt.cdl"
# v2 netlist is hierarchical (sa_core, sa_pe_*, RC_CG_MOD_*): keep every
# module that is not a CDL subckt, drop only the std-cell stubs (L-09)
cat $CDLS | awk 'toupper($1)==".SUBCKT"{print $2}' | sort -u > cdl_cells.txt
awk 'NR==FNR{cell[$1]=1; next} /^module /{m=$2; sub(/\(.*/,"",m); keep=!(m in cell)} keep{print} /^endmodule/{keep=0}' \
    cdl_cells.txt $D/results/sa_top_postroute_pg.v > sa_top_lvs.v
echo "LVS_NETLIST modules=$(grep -c '^module ' sa_top_lvs.v) lines=$(wc -l < sa_top_lvs.v) cdl_cells=$(wc -l < cdl_cells.txt)"
cp $GPDK/pvs/pvs_control_file .
SP=""; for c in $CDLS; do SP="${SP}schematic_path \"$c\" cdl;\n"; done
sed -e "s#^// *layout_path \"CELLNAME.gds\" gdsii;#layout_path \"$GDS\" gdsii;#" \
    -e 's#^// *layout_primary "CELLNAME";#layout_primary "sa_top";#' \
    -e "s#^// *schematic_path \"CELLNAME.spice\" spice;#${SP}schematic_path \"$W/sa_top_lvs.v\" verilog;#" \
    -e 's#^// *schematic_primary "CELLNAME";#schematic_primary "sa_top";#' $GPDK/pvs/pvlLVS.rul > pvlLVS.rul
echo "lvs_delete_cell FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64 FILL1LVT FILL1HVT;" >> pvlLVS.rul
# Genus clock-gating modules left without ports or cells ("module RC_CG_MOD_6 ();"
# then "endmodule"): no layout counterpart, first v2 LVS listed them as
# "** missing inst **". Delete them like the fillers.
EMPTY=$(awk '/^module .*\(\);/{m=$2; getline; if ($1=="endmodule") print m}' sa_top_lvs.v | tr '\n' ' ')
echo "LVS_EMPTY_MODULES $EMPTY"
[ -n "$EMPTY" ] && echo "lvs_delete_cell $EMPTY;" >> pvlLVS.rul
grep -nE '^(layout_path|layout_primary|schematic_path|schematic_primary|lvs_delete_cell)' pvlLVS.rul
t0=$(date +%s)
pvs -lvs -dp 4 -spice sa_top.lay.sp pvlLVS.rul </dev/null > pvs_lvs.log 2>&1; rc=$?
echo "PVS_LVS rc=$rc $(( $(date +%s)-t0 )) s dir=$W"
grep -E 'Run Result|Run Summary' sa_top.lvsrpt.cls 2>/dev/null | head -4
grep -E 'insts vs|nets vs|pins vs' sa_top.lvsrpt.cls 2>/dev/null | head -6
