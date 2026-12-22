#!/bin/bash
# Baseline 200 MHz rerun on Alma. Each step logs to its own tool log;
# this driver only records start/end/status per step.
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=~/projects/systolic_array_int8
OUT=$P/runs/baseline_200_alma
mkdir -p $OUT
LOG=$OUT/driver.log
: > $LOG
step() {  # step <name> <dir> <cmd...>
  local name=$1 dir=$2; shift 2
  echo "$(date '+%F %T') START $name" | tee -a $LOG
  local t0=$(date +%s)
  ( cd $dir && "$@" ) > $OUT/$name.out 2>&1 </dev/null
  local rc=$?
  echo "$(date '+%F %T') END   $name rc=$rc  $(( $(date +%s) - t0 ))s" | tee -a $LOG
  return $rc
}
cd $P
# old outputs (kept in git tag v1.0-lab and in /mnt/e original)
rm -rf synthesis/dft_run/{outputs,test_scripts,reports,logs,MODUS,fv,rtl_fv_map_db} \
       physical_design/{logs,reports,results,work,timingReports}

step synth   $P/synthesis               ./run_synth_dft.sh || { echo "STOP: synth failed" | tee -a $LOG; exit 1; }
step lec     $P/equivalence_checking    ./run_lec.sh
step atpg    $P/synthesis               ./run_atpg.sh
step gls_syn $P/simulation              ./run_gls.sh syn
step pnr     $P/physical_design         ./run_pnr.sh all
if [ -f $P/physical_design/results/sa_top_postroute.v ]; then
  step gls_route      $P/simulation ./run_gls.sh route
  step gls_route_slow $P/simulation ./run_gls.sh route sdf slow
  step gls_route_fast $P/simulation ./run_gls.sh route sdf fast
fi
echo "$(date '+%F %T') ALL_DONE" | tee -a $LOG
