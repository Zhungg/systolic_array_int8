# ant_probe.tcl - try ant_fix.tcl on sa_06_route.enc without saving (L-37 probe)
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route)
apply_dont_use
set_db design_flow_effort extreme
set_db route_detail_fix_antenna true
set_db opt_hold_target_slack 0.03
set R [file join $RPT route probe2]; file mkdir $R
source [file join $V2 scripts ant_fix.tcl]
check_antenna -out_file [file join $R antenna.rpt]
check_drc -limit 1000 -out_file [file join $R drc.rpt]
check_connectivity -type regular -out_file [file join $R conn.rpt]
check_place [file join $R check_place.rpt]
time_design -post_route -expanded_views -drv_report -report_dir [file join $R timing] -report_prefix p2
time_design -post_route -hold -expanded_views -report_dir [file join $R timing] -report_prefix p2
report_skew_groups -out_file [file join $R skew_groups.rpt]
puts "ANT_PROBE_DONE"
