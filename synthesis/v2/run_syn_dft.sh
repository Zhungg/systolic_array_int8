#!/bin/bash
#=============================================================================
# run_syn_dft.sh - sa_top v2 synthesis + scan insertion (gates G5, G6)
#
#   usage: CLK_PERIOD=2.4 [PLE=1] [RUN_TAG=s4a_p2p4] bash synthesis/v2/run_syn_dft.sh
#   results: synthesis/v2_runs/<RUN_TAG, default dft_p<period>>/ (reports/, outputs/, logs/)
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
export PROJ_ROOT
: "${CLK_PERIOD:?CLK_PERIOD not set}"
export PCLK_PERIOD=${PCLK_PERIOD:-10.0}
RD=$PROJ_ROOT/synthesis/v2_runs/${RUN_TAG:-dft_p${CLK_PERIOD/./p}}
export PLE=${PLE:-0}
rm -rf "$RD"; mkdir -p "$RD/logs"
SDC_TOOL=genus bash "$PROJ_ROOT/constraints/v2/gen_sdc_v2.sh" "$RD" || exit 2
export SDC=$RD/sa_top_v2_func.sdc
cd "$RD" || exit 1
t0=$(date +%s)
genus -no_gui -batch -files "$SCRIPT_DIR/syn_dft.tcl" -log logs/genus </dev/null > logs/console.log 2>&1
rc=$?
echo "genus rc=$rc ($(( $(date +%s) - t0 )) s)"
grep -q SYN_DFT_DONE logs/console.log || { echo FAILED; grep -m10 -E '^Error|\*\*ERROR' logs/genus.log*; exit 3; }
grep -E '^(G5_|SYNC_|LP_CG|OAI32|PLE_|  ICG_TE)' logs/console.log
grep -E '^(clk|pclk) ' reports/qor.rpt | tail -2; grep -E 'Total Cell Area' reports/qor.rpt
