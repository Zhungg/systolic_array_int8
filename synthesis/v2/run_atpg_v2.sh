#!/bin/bash
#=============================================================================
# run_atpg_v2.sh - Modus ATPG on the v2 scan netlist (S4b)
#
#   usage: RUN_TAG=s4a_p2p4 [MODUS_TCL=<script>] [ATPG_TIMEOUT=s] \
#          bash synthesis/v2/run_atpg_v2.sh
#   input : synthesis/v2_runs/<RUN_TAG>/test_scripts/   (Genus write_dft_atpg)
#   script: MODUS_TCL, default test_scripts/runmodus.atpg.tcl (Genus generated)
#           relative paths are taken from the run directory
#   output: <run dir>/logs/modus_<script name>.log,
#           <run dir>/test_scripts/testresults/ (Modus workdir)
#
# Environment rules are the v1 ones (synthesis/run_atpg.sh, PNR_LOG L-03):
#   * license + environment from ~/modus_env.sh (flow_config.sh NOT sourced)
#   * DISPLAY unset -> command-line framework
#   * QF_LD_LIBRARY_PATH: openmpi, itcl, ICU and OA libraries for Alma 9
#   * QF_TCL_PATH: repaired Tcl overlay built by synthesis/modus_overlay.sh,
#     kept outside the repo (Cadence files)
#   * on a Tcl error Modus waits at its prompt -> timeout guards the run
#=============================================================================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
M=/opt/eda/cadence/MODUS201
T=$M/tools.lnx86
OVL=${MODUS_TCL_OVERLAY:-$HOME/eda_overlay/modus201_tcl}
: "${RUN_TAG:?RUN_TAG not set (synthesis/v2_runs/<RUN_TAG>)}"

# cell Verilog for build_model: read from flow_config.sh in a child shell only
# (sourcing it here would reload ~/.bashrc and drop the Modus license, L-03)
SIM_LIB_FUNC=${SIM_LIB_FUNC:-$(bash -c "source $PROJ_ROOT/flow_config.sh >/dev/null 2>&1; echo \$SIM_LIB_FUNC")}
[ -f "$SIM_LIB_FUNC" ] || { echo "SIM_LIB_FUNC not found: $SIM_LIB_FUNC"; exit 1; }
export SIM_LIB_FUNC

[ -f "$OVL/framework/fwinit.tcl" ] || bash "$PROJ_ROOT/synthesis/modus_overlay.sh" || exit 1

RD=$PROJ_ROOT/synthesis/v2_runs/$RUN_TAG
cd "$RD" || exit 1
TCL=${MODUS_TCL:-test_scripts/runmodus.atpg.tcl}
[ -f "$TCL" ] || { echo "Modus script not found: $TCL"; exit 1; }
name=$(basename "$TCL" .tcl)
mkdir -p logs
echo "ATPG run directory: $RD   script: $TCL"
t0=$(date +%s)
(
    unset DISPLAY
    # shellcheck disable=SC1090
    source ~/modus_env.sh >/dev/null
    export QF_TCL_PATH=$OVL
    export QF_LD_LIBRARY_PATH="$T/tb/openmpi/lib:$T/tcltk/install/lib:$T/lib/64bit/RHEL/RHEL7:$M/oa_v22.60.030/lib/linux_rhel60_64/opt"
    export PROJ_ROOT RD
    timeout ${ATPG_TIMEOUT:-7200} modus -file "$TCL" </dev/null > "logs/modus_$name.log" 2>&1
)
rc=$?
echo "rc=$rc ($(( $(date +%s) - t0 )) s)  log: $RD/logs/modus_$name.log"
grep -nE "errors out|invalid command|^ERROR|^ *ERROR \(|TCM-96" "logs/modus_$name.log" | head -10
