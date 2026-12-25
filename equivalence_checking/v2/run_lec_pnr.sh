#!/bin/bash
#=============================================================================
# run_lec_pnr.sh - Conformal LEC of the routed netlist against the Genus
#                  scan netlist (S7f), dofile equivalence_checking/v2/pnr_to_syn.do
#
#   usage: RUN_TAG=p3p4_u60_mvt [SYN_TAG=s4a_p3p4] bash equivalence_checking/v2/run_lec_pnr.sh
#   output: equivalence_checking/v2/work/pnr_<RUN_TAG>/{lec.log,lec.console}
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# flow_config.sh (v1) sets SYN_TAG=$RUN_TAG: keep the caller's value first
V2_SYN_TAG=${SYN_TAG:-s4a_p3p4}
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
: "${RUN_TAG:?RUN_TAG not set (physical_design/v2_runs/<RUN_TAG>)}"
SYN_TAG=$V2_SYN_TAG
W=$SCRIPT_DIR/work/pnr_$RUN_TAG
mkdir -p "$W"
export NET_SYN=$PROJ_ROOT/synthesis/v2_runs/$SYN_TAG/outputs/sa_top_v2_dft.v
export NET_PNR=$PROJ_ROOT/physical_design/v2_runs/$RUN_TAG/results/sa_top_postroute.v
export LIB_SVT=$GSCLIB/timing/slow_vdd1v0_basicCells.lib
# the LVT/HVT liberty (PDK, and the v2_libs copies) name their scan test
# cells "test_cell (LVT)" / "test_cell (HVT)": Conformal stops with
# PARSE_ERROR "syntax error near token 'LVT'" (first run). Copies in $W with
# "test_cell ()", nothing else changed; the PDK is only read.
for v in lvt hvt; do
    V=$(echo $v | tr a-z A-Z)
    src=$PROJ_ROOT/physical_design/v2_libs/slow_vdd1v0_basicCells_$v.lib
    [ -f "$src" ] || { echo "not found: $src"; exit 1; }
    sed "s/test_cell ($V)/test_cell ()/" "$src" > "$W/slow_vdd1v0_basicCells_${v}_lec.lib"
    echo "LEC_LIB $v test_cell lines changed: $(grep -c "test_cell ($V)" "$src")"
done
export LIB_LVT=$W/slow_vdd1v0_basicCells_lvt_lec.lib
export LIB_HVT=$W/slow_vdd1v0_basicCells_hvt_lec.lib
export LEC_LOG=$W/lec.log
for f in "$NET_SYN" "$NET_PNR" "$LIB_SVT" "$LIB_LVT" "$LIB_HVT"; do [ -f "$f" ] || { echo "not found: $f"; exit 1; }; done
cd "$W" || exit 2
t0=$(date +%s)
lec -xl -nogui -dofile "$SCRIPT_DIR/pnr_to_syn.do" </dev/null > lec.console 2>&1
rc=$?
echo "== lec rc=$rc ($(( $(date +%s) - t0 )) s)"
grep -E '^ *(Equivalent|Non-equivalent|Aborted|Abort|Not-compared|Inconclusive)' lec.console | tail -6
grep -E '^// (Error|Warning): ' lec.console | sort | uniq -c | sort -rn | head
