#!/bin/bash
#=============================================================================
# run_regress.sh - S3 regression of sa_top v2 on VCS + URG (docs/VPLAN_v2.md)
#
#   usage: bash tb/v2/run_regress.sh                  (all tests, seeds 1..5)
#          TESTS="t_smoke" SEEDS="1" bash tb/v2/run_regress.sh
#          NOCOV=1 ...   compile without coverage (faster debug)
#   output: tb/v2/work/ (simv, logs/, simv.vdb, urgReport/, summary.txt)
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
TESTS=${TESTS:-"t_smoke t_rand_gemm t_corner_values t_postproc_sweep t_backpressure t_bank t_errors t_csr_access t_cfg_commit_busy t_perf t_reset_mid t_clk_ratio t_test_mode"}
SEEDS=${SEEDS:-"1 2 3 4 5"}
W=$SCRIPT_DIR/work
mkdir -p "$W/logs"; cd "$W" || exit 1

# file list: RTL (relative to the repo root) + TB
grep -v -E '^[[:space:]]*(#|$)' "$PROJ_ROOT/rtl/filelist_v2.f" | sed "s#^#$PROJ_ROOT/#" > files.f
printf '%s\n' "$SCRIPT_DIR/sa_tb_pkg.sv" "$SCRIPT_DIR/sa_sva.sv" "$SCRIPT_DIR/tb_sa_top.sv" >> files.f

# code coverage only on the DUT (the bound sa_sva instance excluded)
printf '+tree tb_sa_top.dut\n-module sa_sva\n' > cm_hier.cfg

CM="line+cond+tgl+fsm+branch+assert"
if [ -n "$NOCOV" ]; then COV=""; RCOV=""; else
    COV="-cm $CM -cm_dir simv.vdb -cm_hier cm_hier.cfg"
    RCOV="-cm $CM"
fi

rm -rf simv simv.daidir csrc
[ -z "$KEEPVDB" ] && rm -rf simv.vdb urgReport
vcs -full64 -sverilog -timescale=1ns/1ps -assert svaext -top tb_sa_top -f files.f \
    $COV -l logs/compile.log </dev/null > /dev/null 2>&1
rc=$?
if [ $rc -ne 0 ] || [ ! -x simv ]; then
    echo "COMPILE FAILED rc=$rc"; grep -E '^(Error|Warning)-' -A4 logs/compile.log | head -60; exit 2
fi
echo "compile OK: $(grep -cE '^Warning-' logs/compile.log) warnings"

: > summary.txt
for t in $TESTS; do for s in $SEEDS; do
    log=logs/${t}_s$s.log
    timeout 1800 ./simv +TEST=$t +SEED=$s $RCOV ${RCOV:+-cm_name ${t}_s$s} -l $log </dev/null > /dev/null 2>&1
    res=$(grep -m1 -E 'TEST (PASSED|FAILED)' $log)
    nerr=$(grep -cE 'failed at|^ERROR|^Error' $log)
    clk=$(grep -m1 -o 'ratio [0-9][0-9.]*' $log)
    printf '%-18s seed %-2s %-28s asrt/err lines %-4s %s\n' $t $s "${res:-NO RESULT}" $nerr "$clk" | tee -a summary.txt
done; done
echo "PASS $(grep -c 'TEST PASSED' summary.txt) / $(wc -l < summary.txt)"

if [ -z "$NOCOV" ]; then
    urg -full64 -dir simv.vdb -format both -report urgReport -log logs/urg.log </dev/null > /dev/null 2>&1
    echo "urg rc=$?"
fi
