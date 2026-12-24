#=============================================================================
# 05h_hold.tcl - sa_top v2: pick the CTS configuration + extra hold pass (S5e)
#
# User 2026-12-24: CTS_PICK=A (CCOpt default; clock power 0.743 mW vs 0.899 mW
# for the flexible H-tree B), and one more hold pass right after CTS because
# opt_design -post_cts -hold in 05_cts left hold WNS -0.001 ns (36 paths).
# Hold target 30 ps = plan Phase 7 margin (>= 30 ps).
# Output: results/sa_05_cts.enc, reports/cts_hold/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set PICK [expr {[info exists ::env(CTS_PICK)] ? $::env(CTS_PICK) : "A"}]
read_db [file join $RES sa_05_cts_$PICK.enc]
apply_dont_use
set R [file join $RPT cts_hold]
file mkdir $R
puts "CTS_PICK = $PICK"

set_db design_flow_effort extreme
set_db opt_hold_target_slack 0.03
opt_design -post_cts -hold -report_dir [file join $R opt_hold] -report_prefix sa_hold

set f [file join $R check_place.rpt]
check_place $f
set fh [open $f r]; set txt [read $fh]; close $fh
set nv 0; regexp {Total instances with placement violations:\s*(\d+)} $txt -> nv
puts "CHECK_PLACE = $nv"
if {$nv > 0} { error "05h_hold: $nv placement violations" }
puts "HOLD_INSTS = [llength [get_db insts]]"
write_db $DB(cts)                                ;# before the reports (L-33)

time_design -post_cts -expanded_views -path_report -slack_report -drv_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_hold
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
time_design -post_cts -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_hold
set_db timing_enable_simultaneous_setup_hold_mode true   ;# removal (L-34)
report_timing -check_type removal -max_paths 3 > [file join $R removal.rpt]
puts "STAGE_05h_HOLD_DONE"
