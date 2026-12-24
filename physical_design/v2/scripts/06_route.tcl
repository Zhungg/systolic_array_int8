#=============================================================================
# 06_route.tcl - sa_top v2 routing in three phases (S5f, agreed 2026-12-24)
#
#   06a global route : eval_legacy {globalRoute}  (Stylus 23.11 has no
#                      route_global; help: route_global_detail / route_detail
#                      only) -> congestion
#   06b detail route : route_detail -> DRC, connectivity, antenna, via
#                      report, post-route timing before any optimisation
#   06c optimisation : opt_design -post_route -setup -hold (hold target 30 ps)
#                      -> same checks again
# Settings (innovus-block ch12): timing + SI driven routing, multi-cut via
# effort medium, antenna fix by layer jumping + ANTENNA diodes, effort extreme.
# Clock nets were routed by clock_opt_design (05) and are kept.
# DBs: results/sa_06a_groute.enc, sa_06b_droute.enc, sa_06_route.enc
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(cts)
apply_dont_use
set R [file join $RPT route]
file mkdir $R

proc phys_checks {tag} {
    upvar R R
    set d [file join $R $tag]
    file mkdir $d
    check_drc -limit 100000 -out_file [file join $d drc.rpt]
    check_connectivity -type regular -out_file [file join $d connectivity.rpt]
    check_antenna -out_file [file join $d antenna.rpt]
    report_route -summary   > [file join $d route_summary.rpt]
    report_route -multi_cut > [file join $d route_multicut.rpt]
}
proc timing_checks {tag} {
    upvar R R
    set d [file join $R $tag]
    time_design -post_route -expanded_views -path_report -slack_report -drv_report -num_paths 10 \
        -report_dir [file join $d timing] -report_prefix sa_$tag
    time_design -post_route -hold -expanded_views -report_dir [file join $d timing] -report_prefix sa_$tag
}

#---------------- settings ----------------------------------------------------
set_db design_flow_effort extreme
set_db route_design_with_timing_driven true
set_db route_design_with_si_driven true
set_db route_detail_use_multi_cut_via_effort high   ;# L-38 (medium before)
set_db route_detail_fix_antenna true
set_db route_design_antenna_diode_insertion true
set_db route_design_antenna_cell_name ANTENNA
set_db opt_hold_target_slack 0.03

#---------------- 06a0 clock nets (L-35) --------------------------------------
# post-CTS opt and the hold pass moved/added cells under the clock routes
# (clock-net-vs-cell DRC: 102 after CTS, 274 after 05h); the detail router
# does not touch the CTS-routed clock nets, so ECO-route them first and
# check only real wires (-ignore_trial_route skips the eGR signal wires)
proc drc_count {f} {
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {[string match "*No DRC violations were found*" $txt]} { return 0 }
    if {[regexp {Total Violations\s*:\s*(\d+)} $txt -> n]} { return $n }
    return -1
}
file mkdir [file join $R 06a0]
check_drc -ignore_trial_route -limit 100000 -out_file [file join $R 06a0 drc_clock_before.rpt]
puts "CLOCK_DRC_BEFORE = [drc_count [file join $R 06a0 drc_clock_before.rpt]]"
route_design -clock_eco
check_drc -ignore_trial_route -limit 100000 -out_file [file join $R 06a0 drc_clock_after.rpt]
set nc [drc_count [file join $R 06a0 drc_clock_after.rpt]]
puts "CLOCK_DRC_AFTER = $nc"
if {$nc != 0} { error "06_route: clock nets still have $nc DRC violations after route_design -clock_eco" }

#---------------- 06a global route --------------------------------------------
eval_legacy {globalRoute}
file mkdir [file join $R 06a]
report_congestion -overflow > [file join $R 06a congestion_overflow.rpt]
report_congestion -3d -hotspot > [file join $R 06a congestion_3d.rpt]
write_db [file join $RES sa_06a_groute.enc]
puts "ROUTE_06A_DONE"

#---------------- 06b detail route --------------------------------------------
route_detail
write_db [file join $RES sa_06b_droute.enc]
phys_checks 06b
set_db extract_rc_engine post_route
timing_checks 06b
puts "ROUTE_06B_DONE"

#---------------- 06c post-route optimisation ---------------------------------
opt_design -post_route -setup -hold -report_dir [file join $R 06c opt] -report_prefix sa_route_opt
# DRC clean-up after the optimisation ECO (v1: ecoRoute -fix_drc)
route_eco -fix_drc
# antenna ECO on the clock nets: reroute, then a buffer at each violating
# CK pin, then DRV + hold opt and DRC clean-up (L-37)
source [file join $V2 scripts ant_fix.tcl]
# one route_eco -fix_drc pass can leave a few shorts/spacings (min-cut run:
# 1 Metal1 ParallelRunLength spacing, L-39): repeat until clean, max 3 passes
file mkdir [file join $R 06c]
for {set i 1} {$i <= 3} {incr i} {
    set f [file join $R 06c drc_eco_$i.rpt]
    check_drc -limit 100000 -out_file $f
    set n [drc_count $f]
    puts "DRC_ECO_PASS $i before = $n"
    if {$n == 0} break
    route_eco -fix_drc
}
set f [file join $R 06c check_place.rpt]
check_place $f
puts "ROUTE_INSTS = [llength [get_db insts]]"
write_db $DB(route)                                  ;# before the reports (L-33)
phys_checks 06c
timing_checks 06c
report_timing_summary -checks {setup} -expand_views > [file join $R 06c timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 > [file join $R 06c recovery.rpt]
set_db timing_enable_simultaneous_setup_hold_mode true   ;# removal (L-34)
report_timing -check_type removal -max_paths 3 > [file join $R 06c removal.rpt]

#---------------- gate: DRC / opens / antenna = 0 -----------------------------
set nd [drc_count [file join $R 06c drc.rpt]]
set fh [open [file join $R 06c connectivity.rpt] r]; set ct [read $fh]; close $fh
set no 0
foreach id {IMPVFC-92 IMPVFC-96} { if {[regexp "(\\d+) Problem\\(s\\) \\($id\\)" $ct -> k]} { incr no $k } }
set fh [open [file join $R 06c antenna.rpt] r]; set at [read $fh]; close $fh
set na 0; regexp {Total number of process antenna violations:\s*(\d+)} $at -> na
puts "ROUTE_GATE drc=$nd opens=$no antenna=$na"
if {$nd != 0 || $no != 0 || $na != 0} { error "06_route: drc=$nd opens=$no antenna=$na after route_eco -fix_drc" }
puts "STAGE_06_ROUTE_DONE"
