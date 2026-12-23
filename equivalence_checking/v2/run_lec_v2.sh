#!/bin/bash
#=============================================================================
# run_lec_v2.sh - Conformal LEC for sa_top v2 (RTL freeze gate G7)
#
#   usage: CLK_PERIOD=2.4 [RUN_TAG=s4a_p3p4] [STEPS="rtl_to_final fv_map_to_final"] \
#          bash equivalence_checking/v2/run_lec_v2.sh
#   input : synthesis/v2_runs/<RUN_TAG, default dft_p<period>>/outputs/<step>.do (write_do_lec)
#           + fv/sa_top/ (fv_map, written by syn_map)
#   output: <run dir>/lec_<step>.log, console in equivalence_checking/v2/work/
# The dofiles come from Genus write_do_lec: they carry the merged-flop and
# datapath information (a hand-written name-based dofile failed, L-25).
# Test signals: scan_en = 0, test_mode = 0 (-lec_value), resets free.
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
: "${CLK_PERIOD:?CLK_PERIOD not set}"
RUN_TAG=${RUN_TAG:-dft_p${CLK_PERIOD/./p}}
RD=$PROJ_ROOT/synthesis/v2_runs/$RUN_TAG
STEPS=${STEPS:-"rtl_to_final fv_map_to_final"}
W=$SCRIPT_DIR/work/$RUN_TAG
mkdir -p "$W"
cd "$RD" || exit 2
for st in $STEPS; do
    do=outputs/$st.do
    [ -f "$do" ] || { echo "$st: $do not found"; continue; }
    t0=$(date +%s)
    lec -xl -nogui -dofile "$do" </dev/null > "$W/$st.console" 2>&1
    rc=$?
    echo "== $st rc=$rc ($(( $(date +%s) - t0 )) s)"
    grep -E '^ *(Equivalent|Non-equivalent|Abort|Not-compared|Inconclusive)' "$W/$st.console" | tail -6
    grep -E 'Compare Results|FAIL|PASS' "$W/$st.console" | tail -3
done
