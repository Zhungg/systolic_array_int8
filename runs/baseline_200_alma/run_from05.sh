#!/bin/bash
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=~/projects/systolic_array_int8; OUT=$P/runs/baseline_200_alma; LOG=$OUT/driver.log
step() { local name=$1 dir=$2; shift 2
  echo "$(date '+%F %T') START $name" | tee -a $LOG; local t0=$(date +%s)
  ( cd $dir && "$@" ) > $OUT/$name.out 2>&1 </dev/null; local rc=$?
  echo "$(date '+%F %T') END   $name rc=$rc  $(( $(date +%s) - t0 ))s" | tee -a $LOG; return $rc; }
for s in ${STAGES:-05 06 07 08}; do
  step pnr_$s $P/physical_design ./run_pnr.sh $s || { echo "$(date '+%F %T') STOP pnr_$s" | tee -a $LOG; exit 1; }
done
step gls_route      $P/simulation ./run_gls.sh route
step gls_route_slow $P/simulation ./run_gls.sh route sdf slow
step gls_route_fast $P/simulation ./run_gls.sh route sdf fast
echo "$(date '+%F %T') ALL_DONE" | tee -a $LOG
