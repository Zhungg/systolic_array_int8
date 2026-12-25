#!/bin/bash
#=============================================================================
# run_pnr_v2.sh - Innovus batch flow for sa_top v2, one stage per call
#   RUN_TAG=p3p4_u60 [SYN_TAG=s4a_p3p4] [CLK_PERIOD=3.4] [UTIL=0.60] [VT=svt|multi] \
#       bash physical_design/v2/run_pnr_v2.sh 01|02|...
#   01  import (scan netlist + MMMC + LEF)  -> results/sa_01_init.enc
#   02  floorplan + pins                    -> results/sa_02_floorplan.enc
#   03  power grid (ring, M10/M11 stripes, follow-pins) -> results/sa_03_power.enc
#   04  place_opt_design + legalise + ties -> results/sa_04_place.enc
#   05  CTS (CTS_CFG=A|B) -> results/sa_05_cts_<CFG>.enc ; 05h pick + hold -> sa_05_cts.enc
#   06  global / detail route + post-route opt -> results/sa_06_route.enc
#   06v PVS stacked-via ECO (L-38) on sa_06_route.enc
#   07  fillers, signoff checks, netlists, SDF, SPEF, GDS -> results/sa_07_final.enc
#   07s GDS stream-out again with the FOREIGN-fixed LVT/HVT LEF (L-43)
#   08q signoff RC extraction (Quantus, effort signoff) -> results/spef/*.spef
#   08t signoff STA in Tempus (SI) on the 08q SPEFs   -> reports/signoff/08t/
# Inputs : synthesis/v2_runs/<SYN_TAG>/outputs/{sa_top_v2_dft.v, sa_top_v2.scandef}
# SDCs   : generated per run by constraints/v2/gen_sdc_v2.sh (Innovus variant,
#          -datapath_only) into <run dir>/constraints/
# Run dir: physical_design/v2_runs/<RUN_TAG>/{logs,results,reports}
# Same stage mechanics as v1 physical_design/run_pnr.sh: every stage script
# prints STAGE_<n>_*_DONE, the newest Innovus log is checked (L-02).
#=============================================================================
set -o pipefail
V2="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS=$V2/scripts
# flow_config.sh (v1) sets SYN_TAG=$RUN_TAG and CLK_PERIOD=5.0 by default:
# keep the caller's values (or the v2 defaults) first
V2_SYN_TAG=${SYN_TAG:-s4a_p3p4}
V2_CLK_PERIOD=${CLK_PERIOD:-3.4}
source "$V2/../../flow_config.sh" >/dev/null || exit 1
: "${RUN_TAG:?RUN_TAG not set (physical_design/v2_runs/<RUN_TAG>)}"
export SYN_TAG=$V2_SYN_TAG
export CLK_PERIOD=$V2_CLK_PERIOD
export PCLK_PERIOD=${PCLK_PERIOD:-10.0}
export UTIL=${UTIL:-0.60}
export MMMC=multi
# threshold-voltage libraries: svt (gsclib045 only, run p3p4_u60) or multi
# (+ gsclib045_lvt + gsclib045_hvt, decision D10, agreed 2026-12-24)
export VT=${VT:-svt}
export SYN_RUN_DIR=$PROJ_ROOT/synthesis/v2_runs/$SYN_TAG
export PD_RUN_DIR=$PROJ_ROOT/physical_design/v2_runs/$RUN_TAG
export SDC_DIR=$PD_RUN_DIR/constraints
[ -f "$SYN_RUN_DIR/outputs/sa_top_v2_dft.v" ] || { echo "netlist not found in $SYN_RUN_DIR/outputs"; exit 1; }
mkdir -p "$PD_RUN_DIR"/{logs,results,reports} && cd "$PD_RUN_DIR" || exit 1
echo "=== run dir $PD_RUN_DIR  (period $CLK_PERIOD ns, pclk $PCLK_PERIOD ns, util $UTIL, syn $SYN_TAG, vt $VT)"

# the netlist must come from a synthesis run at the same period
syn_p=$(sed -n 's/^# CLK_PERIOD=\([0-9.]*\) .*/\1/p' "$SYN_RUN_DIR/sa_top_v2_func.sdc" | head -1)
[ "$syn_p" = "$CLK_PERIOD" ] || { echo "*** $SYN_TAG was synthesized for $syn_p ns, not $CLK_PERIOD ns"; exit 4; }

run_stage() {
    local n=$1 f name log
    f=$(ls "$SCRIPTS"/${n}_*.tcl 2>/dev/null | head -1)
    [ -z "$f" ] && { echo "No script for stage $n"; exit 2; }
    name=$(basename "$f" .tcl)
    if [ "$n" = 01 ]; then
        SDC_TOOL=innovus bash "$PROJ_ROOT/constraints/v2/gen_sdc_v2.sh" "$SDC_DIR" || exit 4
        # LVT/HVT liberty copies with unique library names (L-36)
        if [ "$VT" = multi ]; then bash "$V2/make_mvt_libs.sh" || exit 4; fi
    fi
    echo "=== $(date +%H:%M:%S) start $name"
    SECONDS=0
    # 08t runs in Tempus (SSV231), every other stage in Innovus
    local tool=$INNOVUS; [ "$n" = 08t ] && tool=${TEMPUS:-tempus}
    $tool -stylus -no_gui -batch -files "$f" -log "logs/$name" </dev/null 2>&1 | tail -5
    # Innovus never overwrites a log: check the newest one (L-02)
    log=$(ls -t logs/$name.log logs/$name.log[0-9]* 2>/dev/null | head -1)
    if ! grep -q "STAGE_${n}_.*_DONE" "$log" 2>/dev/null; then
        echo "*** $name FAILED - see $PD_RUN_DIR/$log (grep -n ERROR)"; exit 3
    fi
    # an SDC command rejected at read time does not stop Innovus (L-29):
    # any **ERROR in the log fails the stage
    if grep -q '^\*\*ERROR' "$log"; then
        echo "*** $name has errors in $PD_RUN_DIR/$log:"; grep '^\*\*ERROR' "$log" | sort | uniq -c | head; exit 3
    fi
    # a library cell named in the SDC/setup that cannot be found is only a
    # warning, but it silently drops the constraint (L-36)
    # (only the message lines: the scripts' own comments are echoed in the log)
    if grep -qE '^\*\*WARN: \(IMPCTE-(285|290)\)' "$log"; then
        echo "*** $name: library cell not found in $PD_RUN_DIR/$log:"; grep -E '^\*\*WARN: \(IMPCTE-(285|290)\)' "$log" | sort | uniq -c | head; exit 3
    fi
    echo "$name $SECONDS" >> logs/stage_runtime.txt
    echo "=== log: $PD_RUN_DIR/$log"
    echo "=== $(date +%H:%M:%S) done  $name (${SECONDS} s)"
}

for s in "${@:?usage: $0 01 [02 ...]}"; do run_stage "$s"; done
