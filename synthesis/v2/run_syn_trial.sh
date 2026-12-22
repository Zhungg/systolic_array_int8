#!/bin/bash
#=============================================================================
# run_syn_trial.sh - S2 synthesis trials of sa_top v2 for several MAC_ARCH
#
#   usage: CLK_PERIOD=3.0 ARCHS="0 1 2" bash synthesis/v2/run_syn_trial.sh
#   results: synthesis/v2_runs/trial_a<arch>_p<period>/ (+ one summary line
#            per run in synthesis/v2_runs/trial_summary.csv)
#=============================================================================
set -o pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
source "$PROJ_ROOT/flow_config.sh" >/dev/null || exit 1
export PROJ_ROOT

: "${CLK_PERIOD:?CLK_PERIOD not set}"
export PCLK_PERIOD=${PCLK_PERIOD:-10.0}
ARCHS=${ARCHS:-"0 1 2"}
OUTROOT=$PROJ_ROOT/synthesis/v2_runs
mkdir -p "$OUTROOT"
CSV=$OUTROOT/trial_summary.csv
[ -f "$CSV" ] || echo "run,arch,period,wns_clk_ps,wns_pclk_ps,wns_pe_ps,tns_ps,cells,seq,area_um2,leak_w,internal_w,switching_w,total_w,cg_flops_pct,runtime_s" > "$CSV"

for a in $ARCHS; do
    tag=trial_a${a}_p${CLK_PERIOD/./p}
    RD=$OUTROOT/$tag
    rm -rf "$RD"; mkdir -p "$RD/logs"
    SDC_TOOL=genus bash "$PROJ_ROOT/constraints/v2/gen_sdc_v2.sh" "$RD" || exit 2
    export MAC_ARCH=$a SDC=$RD/sa_top_v2_func.sdc
    cd "$RD" || exit 1
    t0=$(date +%s)
    echo "=== $(date '+%F %T') start $tag"
    genus -no_gui -batch -files "$SCRIPT_DIR/syn_trial.tcl" -log logs/genus </dev/null > logs/console.log 2>&1
    rc=$?
    t1=$(date +%s)
    if [ $rc -ne 0 ] || ! grep -q SYN_TRIAL_DONE logs/console.log; then
        echo "=== $tag FAILED rc=$rc"; grep -m5 -E '^Error|\*\*ERROR' logs/genus.log*; continue
    fi
    # parse reports (numbers come only from the tool reports; Genus uses ps)
    # qor.rpt lists a "Clock Period" table (clk 2400.0 ...) before the cost
    # group slack table: only read rows after the "Path Slack" header
    wns=$(awk '/Path Slack/ {f=1} f && $1=="clk" {print $2; exit}' reports/qor.rpt)
    wnsp=$(awk '/Path Slack/ {f=1} f && $1=="pclk" {print $2; exit}' reports/qor.rpt)
    pe=$(awk '/Slack:=/ {print $2; exit}' reports/timing_pe.rpt 2>/dev/null)
    tns=$(awk '$1=="Total" && NF==3 {print $2; exit}' reports/qor.rpt)
    cells=$(awk '/Leaf Instance Count/ {print $NF; exit}' reports/qor.rpt)
    seq=$(awk '/Sequential Instance Count/ {print $NF; exit}' reports/qor.rpt)
    area=$(awk '/^Total Cell Area/ {print $NF; exit}' reports/qor.rpt)
    read leak intl sw tot < <(awk '/^ *Subtotal/ {print $2, $3, $4, $5; exit}' reports/power.rpt)
    cg=$(awk '/Total Gated Flip-flops/ {print $(NF-1); exit}' reports/clock_gating.rpt)
    echo "$tag,$a,$CLK_PERIOD,$wns,$wnsp,$pe,$tns,$cells,$seq,$area,$leak,$intl,$sw,$tot,$cg,$((t1-t0))" >> "$CSV"
    echo "=== $(date '+%F %T') done $tag wns=${wns}ps pe=${pe}ps area=$area ($((t1-t0)) s)"
    cd "$PROJ_ROOT"
done
echo SYN_TRIAL_ALL_DONE
