#!/bin/bash
#=============================================================================
# sweep.sh - synthesis + PnR for a list of clock periods (one run per period)
#
#   PERIODS="4.4 4.0 3.6" UTIL=0.60 MMMC=multi ./sweep.sh
#   PERIODS="4.0" STAGES="01 02 03 04" ./sweep.sh        (stop after place)
#
# Run tag: p<period>_u<util%>_<mmmc>, e.g. p4p0_u60_multi
#   synthesis/runs/<tag>/        Genus (skipped if its netlist already exists)
#   physical_design/runs/<tag>/  Innovus
#   runs/<tag>/ + runs/summary.csv   metrics (run_pnr.sh after 07/08)
# A failing period is logged and the sweep moves on to the next one.
#=============================================================================
set -o pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
PERIODS=${PERIODS:?set PERIODS, e.g. PERIODS=\"4.4 4.0\"}
export UTIL=${UTIL:-0.60}
export MMMC=${MMMC:-multi}
STAGES=${STAGES:-all}
mkdir -p runs
LOG=runs/sweep_$(date +%Y%m%d_%H%M%S).log

for p in $PERIODS; do
    u=$(awk -v u="$UTIL" 'BEGIN{printf "%d", u*100+0.5}')
    tag=p${p/./p}_u${u}_${MMMC}
    export CLK_PERIOD=$p RUN_TAG=$tag SYN_TAG=$tag
    echo "=== $(date '+%F %T') $tag (period $p ns, util $UTIL, mmmc $MMMC)" | tee -a "$LOG"
    if [ ! -f "synthesis/runs/$tag/outputs/sa_top_syn_dft.v" ]; then
        if ! bash synthesis/run_synth_dft.sh > "runs/synth_$tag.out" 2>&1; then
            echo "*** $tag synthesis FAILED (runs/synth_$tag.out)" | tee -a "$LOG"; continue
        fi
    fi
    rc=0
    for s in $STAGES; do
        bash physical_design/run_pnr.sh "$s" 2>&1 | tee -a "runs/pnr_$tag.out" || { rc=1; break; }
    done
    if [ $rc -ne 0 ]; then
        echo "*** $tag PnR FAILED (runs/pnr_$tag.out)" | tee -a "$LOG"
    else
        grep -h '^METRICS' "runs/pnr_$tag.out" | tail -1 | tee -a "$LOG"
    fi
done
echo "=== sweep done: $LOG, runs/summary.csv"
