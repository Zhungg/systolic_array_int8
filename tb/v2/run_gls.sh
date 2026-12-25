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
# Timed GLS of the routed netlist (S7c):
#   PD_TAG=p3p4_u60_mvt SDF_CORNER=slow|fast [VCD=1] TB_TCLK=3.4 TB_DLY=0.5 ... bash tb/v2/run_gls.sh
#   TB_DLY: input drive delay after the clock edge in ns (default 0.1); the
#           SDC assumes 0.34..0.68 ns (set_input_delay -min/-max), so 0.5
#   netlist physical_design/v2_runs/<PD_TAG>/results/sa_top_postroute.v (07),
#   SDF results/sa_top_signoff_<corner>.sdf (08q, signoff RC), cell models
#   gsclib045 + _lvt + _hvt (slow or fast .v), specify blocks and timing
#   checks on (no -nospecify / -notimingchecks), SDF compiled with xmsdfc and
#   annotated on tb_sa_top.dut through an SDF command file.
#   VCD=1: VCD of every net under tb_sa_top.dut (Voltus vector-based, S7e).
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
if [ -n "$PD_TAG" ]; then
    : "${SDF_CORNER:?SDF_CORNER=slow|fast with PD_TAG}"
    PDR=$PROJ_ROOT/physical_design/v2_runs/$PD_TAG/results
    NET=$PDR/sa_top_postroute.v
    SDF=$PDR/sa_top_signoff_$SDF_CORNER.sdf
    [ -f "$SDF" ] || { echo "SDF not found: $SDF"; exit 1; }
    GSC=$(dirname "$GSCLIB")
    # source files, not -v: the 3 files share the include guards of the UDPs
    # (`ifdef _udp_def_altos_latch_), so the LVT/HVT files skip altos_latch
    # once the SVT file is read; with -v each file is its own library and the
    # LVT latches cannot see it (xmelab *E,CUVMUR, 169 instances)
    LIBS="$GSCLIB/verilog/${SDF_CORNER}_vdd1v0_basicCells.v"
    for v in lvt hvt; do LIBS="$LIBS $GSC/gsclib045_$v/verilog/${SDF_CORNER}_vdd1v0_basicCells_$v.v"; done
    W=$SCRIPT_DIR/work_gls/${PD_TAG}_sdf_$SDF_CORNER${TB_TCLK:+_t$TB_TCLK}
    # no timing checks on the first flop of the synchronizers (gls_sync.tfile);
    # GLS_SDF: the TB waits for real reset-path delays (t_test_mode)
    TIMING="-tfile $SCRIPT_DIR/gls_sync.tfile -define GLS_SDF"
else
    : "${RUN_TAG:?RUN_TAG not set}"
    NET=$PROJ_ROOT/synthesis/v2_runs/$RUN_TAG/outputs/sa_top_v2_dft.v
    LIBS="-v $SIM_LIB_FUNC"
    W=$SCRIPT_DIR/work_gls/$RUN_TAG${TB_TCLK:+_t$TB_TCLK}
    TIMING="-nospecify -notimingchecks"
fi
[ -f "$NET" ] || { echo "netlist not found: $NET"; exit 1; }
TESTS=${TESTS:-"t_smoke t_rand_gemm t_corner_values t_postproc_sweep t_backpressure t_bank t_errors t_csr_access t_cfg_commit_busy t_perf t_reset_mid t_clk_ratio t_test_mode"}
SEEDS=${SEEDS:-"1"}
mkdir -p "$W/logs"; cd "$W" || exit 1

t0=$(date +%s)
SDFOPT=""
if [ -n "$PD_TAG" ]; then
    xmsdfc "$SDF" -output sa_top.sdf.X -logfile logs/xmsdfc.log </dev/null > /dev/null 2>&1 || { echo "xmsdfc failed (logs/xmsdfc.log)"; exit 2; }
    printf 'COMPILED_SDF_FILE = "sa_top.sdf.X",\nSCOPE = tb_sa_top.dut,\nLOG_FILE = "logs/sdf_annotate.log";\n' > sdf.cmd
    SDFOPT="-sdf_cmd_file sdf.cmd"
fi
xrun -64bit -sv -timescale 1ns/1ps -define GLS ${TB_TCLK:+-define TB_TCLK=$TB_TCLK} ${TB_DLY:+-define TB_DLY=$TB_DLY} \
     $TIMING $SDFOPT \
     -access +r -top tb_sa_top \
     $LIBS "$NET" \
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
    elif [ -n "$VCD" ]; then
        printf 'database -open dut_vcd -vcd -into %s_s%s.vcd\nprobe -create tb_sa_top.dut -depth all -all -database dut_vcd\nrun\nexit\n' $t $s > run_${t}_s$s.tcl
        IN="-input run_${t}_s$s.tcl"
    else IN=""; fi
    t1=$(date +%s)
    timeout 7200 xrun -R -snapshot gls -xmlibdirname xcelium.d $IN +TEST=$t +SEED=$s $PLUSARGS -l $log </dev/null > /dev/null 2>&1
    res=$(grep -m1 -E 'TEST (PASSED|FAILED)' $log)
    nerr=$(grep -cE '^ERROR|\*E,' $log)
    # timing-check messages of the cell models (SDF runs only)
    ntv=$(grep -c 'Timing violation' $log)
    printf '%-18s seed %-2s %-28s err lines %-4s timing viol %-5s %5s s\n' $t $s "${res:-NO RESULT}" $nerr $ntv $(( $(date +%s) - t1 )) | tee -a summary.txt
done; done
echo "PASS $(grep -c 'TEST PASSED' summary.txt) / $(wc -l < summary.txt)"
