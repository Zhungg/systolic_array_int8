#!/bin/bash
#=============================================================================
# run_pattern_sim.sh - simulate the Modus ATPG patterns on the scan netlist
# (S4c), zero delay, parallel scan load (write_vectors -scanformat parallel)
#
#   usage: RUN_TAG=s4a_p3p4 [EXPS="sa_chain sa_static sa_dynamic"] \
#          bash synthesis/v2/run_pattern_sim.sh
#   input : synthesis/v2_runs/<RUN_TAG>/test_scripts/ (netlist + Modus vectors)
#   output: <run dir>/test_scripts/xrun_<exp>.log
# Same xrun options as the Genus template test_scripts/run_fullscan_sim, which
# still names the template experiment sa_top_atpg (ts1/ts2): this script runs
# one simulation per experiment of synthesis/v2/atpg_v2.tcl instead.
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
: "${RUN_TAG:?RUN_TAG not set}"
cd "$PROJ_ROOT/synthesis/v2_runs/$RUN_TAG" || exit 1
WORKDIR=./test_scripts
V=$WORKDIR/testresults/verilog
for exp in ${EXPS:-sa_chain sa_static sa_dynamic}; do
    data=$(ls $V/VER.FULLSCAN.$exp.data.*.verilog 2>/dev/null | head -1)
    [ -n "$data" ] || { echo "$exp: no vector data file"; continue; }
    log=$WORKDIR/xrun_$exp.log
    t0=$(date +%s)
    xrun \
        +access+rwc +xmstatus +xm64bit \
        +TESTFILE1=$data \
        +HEARTBEAT +FAILSET \
        +xmtimescale+1ns/1ps +xmoverride_timescale +xmseq_udp_delay+2ps \
        +libext+.v+.V+.z+.Z+.gz \
        +xmlibdirname+$WORKDIR/xcelium_$exp \
        -l $log \
        -v "$SIM_LIB_FUNC" \
        $WORKDIR/sa_top.test_netlist.v \
        $V/VER.FULLSCAN.$exp.mainsim.v </dev/null > /dev/null 2>&1
    rc=$?
    echo "== $exp rc=$rc ($(( $(date +%s) - t0 )) s)  data=$(basename $data)"
    grep -iE "miscompare|compares|good compare|TEST (PASS|FAIL)|\*E,|Error" $log | tail -6
done
