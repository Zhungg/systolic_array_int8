#!/bin/bash
#=============================================================================
# run_gls.sh - zero-delay gate-level simulation of the scan netlist (S4c)
#              with the S3 testbench (tb_sa_top.sv, `define GLS)
#
#   usage: RUN_TAG=s4a_p3p4 [TESTS="..."] [SEEDS="1"] [TCF=1] [TB_TCLK=3.4] \
#          [PLUSARGS="+RDY=100 +RATIO=294"] bash tb/v2/run_gls.sh
#   (+RATIO = PCLK/clk period ratio x 100: 294 -> PCLK 9.996 ns at clk 3.4 ns)
#   TB_TCLK: core clock period of the TB in ns (default 2.4, tb_sa_top.sv);
#            set it to the SDC period when the TCF is used for power
#   input : synthesis/v2_runs/<RUN_TAG>/outputs/sa_top_v2_dft.v + $SIM_LIB_FUNC
#   output: tb/v2/work_gls/<RUN_TAG>/ (logs/, summary.txt, <test>_s<seed>.tcf)
# Zero delay: -nospecify -notimingchecks (no SDF; timed GLS comes after PnR).
# sa_sva.sv is not compiled: it binds to RTL-internal signals.
# The scan ports are tied off in the TB (scan_en = 0, scan_in_* = 0).
# TCF=1: the activity of tb_sa_top.dut is written with Xcelium dumptcf
#        (S4d power with real switching activity).
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
: "${RUN_TAG:?RUN_TAG not set}"
NET=$PROJ_ROOT/synthesis/v2_runs/$RUN_TAG/outputs/sa_top_v2_dft.v
[ -f "$NET" ] || { echo "netlist not found: $NET"; exit 1; }
TESTS=${TESTS:-"t_smoke t_rand_gemm t_corner_values t_postproc_sweep t_backpressure t_bank t_errors t_csr_access t_cfg_commit_busy t_perf t_reset_mid t_clk_ratio t_test_mode"}
SEEDS=${SEEDS:-"1"}
W=$SCRIPT_DIR/work_gls/$RUN_TAG${TB_TCLK:+_t$TB_TCLK}
mkdir -p "$W/logs"; cd "$W" || exit 1

t0=$(date +%s)
xrun -64bit -sv -timescale 1ns/1ps -define GLS ${TB_TCLK:+-define TB_TCLK=$TB_TCLK} \
     -nospecify -notimingchecks \
     -access +r -top tb_sa_top \
     -v "$SIM_LIB_FUNC" "$NET" \
     "$SCRIPT_DIR/sa_tb_pkg.sv" "$SCRIPT_DIR/tb_sa_top.sv" \
     -elaborate -snapshot gls -xmlibdirname xcelium.d \
     -l logs/elab.log </dev/null > /dev/null 2>&1
rc=$?
echo "elaborate rc=$rc ($(( $(date +%s) - t0 )) s)"
grep -E '\*(E|F),' logs/elab.log | head -20
[ $rc -eq 0 ] || exit 2
grep -cE '\*W,' logs/elab.log | sed 's/^/elab warnings: /'

: > summary.txt
for t in $TESTS; do for s in $SEEDS; do
    log=logs/${t}_s$s.log
    if [ -n "$TCF" ]; then
        printf 'dumptcf -scope tb_sa_top.dut -output %s_s%s.tcf -overwrite\nrun\nexit\n' $t $s > run_${t}_s$s.tcl
        IN="-input run_${t}_s$s.tcl"
    else IN=""; fi
    t1=$(date +%s)
    timeout 7200 xrun -R -snapshot gls -xmlibdirname xcelium.d $IN +TEST=$t +SEED=$s $PLUSARGS -l $log </dev/null > /dev/null 2>&1
    res=$(grep -m1 -E 'TEST (PASSED|FAILED)' $log)
    nerr=$(grep -cE '^ERROR|\*E,' $log)
    printf '%-18s seed %-2s %-28s err lines %-4s %5s s\n' $t $s "${res:-NO RESULT}" $nerr $(( $(date +%s) - t1 )) | tee -a summary.txt
done; done
echo "PASS $(grep -c 'TEST PASSED' summary.txt) / $(wc -l < summary.txt)"
