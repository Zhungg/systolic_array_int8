#!/bin/bash
#=============================================================================
# run_pnr.sh - Innovus batch flow, one stage per call (or all)
#   ./run_pnr.sh 01        import            -> results/sa_01_init.enc
#   ./run_pnr.sh 02        floorplan + pins
#   ./run_pnr.sh 03        power grid
#   ./run_pnr.sh 04        place + tie cells
#   ./run_pnr.sh 05        CTS + post-CTS setup/hold opt
#   ./run_pnr.sh 06        route + post-route setup/hold opt
#   ./run_pnr.sh 07        fillers, checks, reports, netlist, SDF, GDS
#   ./run_pnr.sh 08        Voltus static IR drop (optional, after 07)
#   ./run_pnr.sh all       01..08 in sequence, stops at the first failure
#   ./run_pnr.sh metrics   only (re)collect runs/<tag>/ + runs/summary.csv
# Run parameters come from the environment (see flow_config.sh, section 6):
#   RUN_TAG=p4p0_u60 CLK_PERIOD=4.0 UTIL=0.60 MMMC=multi ./run_pnr.sh all
# Without RUN_TAG everything stays in physical_design/ (v1.0 layout).
# Open any stage DB in the GUI (via VNC), from the run directory:
#   innovus -stylus   then   read_db results/sa_05_cts.enc
#=============================================================================
set -o pipefail
SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts"
source "$SCRIPTS/../../flow_config.sh" || exit 1
mkdir -p "$PD_RUN_DIR" && cd "$PD_RUN_DIR" || exit 1
mkdir -p logs results reports
echo "=== run dir $PD_RUN_DIR  (period $CLK_PERIOD ns, util $UTIL, mmmc $MMMC, syn $SYN_RUN_DIR)"

# The SDCs belong to the synthesis run. Generate them if that run predates
# gen_sdc.sh, and refuse to mix a netlist with a different CLK_PERIOD.
check_sdc() {
    local f=$SDC_DIR/sa_top_func.sdc
    if [ ! -f "$f" ]; then
        bash "$PROJ_ROOT/constraints/gen_sdc.sh" "$SDC_DIR" || exit 4
    fi
    if ! grep -q "^# CLK_PERIOD=$CLK_PERIOD ns" "$f"; then
        echo "*** $f was generated for another period:"
        grep '^# CLK_PERIOD=' "$f"
        echo "    set CLK_PERIOD to match, or use a synthesis run (SYN_TAG) made for $CLK_PERIOD ns"
        exit 4
    fi
}

run_stage() {
    local n=$1
    local f
    f=$(ls "$SCRIPTS"/${n}_*.tcl 2>/dev/null | head -1)
    [ -z "$f" ] && { echo "No script for stage $n"; exit 2; }
    local name
    name=$(basename "$f" .tcl)
    [ "$n" = 01 ] && check_sdc
    echo "=== $(date +%H:%M:%S) start $name"
    SECONDS=0
    $INNOVUS -stylus -no_gui -batch -files "$f" -log "logs/$name" </dev/null 2>&1 | tail -5
    # Innovus never overwrites a log: a rerun writes logs/$name.log1, .log2 ...
    # -> always check the newest one (an old .log would give a false verdict).
    local log
    log=$(ls -t logs/$name.log logs/$name.log[0-9]* 2>/dev/null | head -1)
    if ! grep -q "STAGE_${n}_.*_DONE" "$log" 2>/dev/null; then
        echo "*** $name FAILED - see $PD_RUN_DIR/$log (grep -n ERROR)"
        exit 3
    fi
    echo "$name $SECONDS" >> logs/stage_runtime.txt
    echo "=== log: $PD_RUN_DIR/$log"
    echo "=== $(date +%H:%M:%S) done  $name (${SECONDS} s)"
}

metrics() { python3 "$SCRIPTS/collect_metrics.py" || echo "*** collect_metrics failed (flow results are not affected)"; }

case "$1" in
    all)     for s in 01 02 03 04 05 06 07 08; do run_stage $s; done; metrics ;;
    metrics) metrics ;;
    07|08)   run_stage "$1"; metrics ;;
    *)       run_stage "${1:?usage: $0 01..08|all|metrics}" ;;
esac
