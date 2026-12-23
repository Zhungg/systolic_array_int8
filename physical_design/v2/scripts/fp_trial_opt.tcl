#=============================================================================
# fp_trial_opt.tcl - floorplan review: trial place_opt_design (no power grid)
#   reads results/sa_02_floorplan.enc -> results/trial_placeopt.enc,
#   reports/fp_review/opt/ ; the stage DBs are not touched
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(fp)
apply_dont_use
set R [file join $RPT fp_review opt]
file mkdir $R
# pins of this floorplan, for the bus-order check (pins_ana.py)
set fh [open [file join $R pins.txt] w]
foreach p [get_db ports] { puts $fh "[get_db $p .name] [get_db $p .layer.name] [join [get_db $p .location]]" }
close $fh
read_def $SCANDEF
place_opt_design
# place_opt_design skips its final place_detail (IMPOPT-7329, also in v1): legalise
check_place [file join $R check_place.rpt]
place_detail
check_place [file join $R check_place_legal.rpt]
time_design -pre_cts -path_report -slack_report -drv_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_trialopt
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R recovery.rpt]
report_timing -from [all_inputs]  -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R in2reg.rpt]
report_timing -to   [all_outputs] -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R reg2out.rpt]
report_congestion -overflow    > [file join $R congestion_overflow.rpt]
report_congestion -3d -hotspot > [file join $R congestion_3d.rpt]
puts "TRIALOPT_INSTS = [llength [get_db insts]]"
write_db [file join $RES trial_placeopt.enc]
puts "FP_TRIAL_OPT_DONE"
