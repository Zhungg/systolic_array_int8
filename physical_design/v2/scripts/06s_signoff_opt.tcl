#=============================================================================
# 06s_signoff_opt.tcl - post-route setup + hold optimisation on signoff RC (S6c)
# 06/06v optimise on TQuantus (extract effort medium): 07 reported setup
# +0.014 ns, the signoff RC of 08q -0.063 ns (Innovus) / -0.058 ns (Tempus SI,
# 32 reg2reg endpoints). Here the same DB is optimised with Quantus signoff
# extraction (08q settings, CCL layer map, L-46), hold target 30 ps.
# Then 07 + PVS DRC/fill/antenna/LVS + 08q + 08t again.
# in : results/sa_06_route.enc (after 06v)
# out: results/sa_06_route.enc (overwritten), reports/route/06s/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route) -lef_files [lef_list]
apply_dont_use
set R [file join $RPT route 06s]
file mkdir $R
set_db design_flow_effort extreme
set_db route_design_with_timing_driven true
set_db route_design_with_si_driven true
set_db route_detail_use_multi_cut_via_effort high
set_db route_detail_fix_antenna true
set_db opt_hold_target_slack 0.03
# first run (target 0): Innovus +0.006 ns after opt, -0.006 ns after 07
# fillers, Tempus SI -0.018 ns (5 reg2reg endpoints): 30 ps setup margin
set_db opt_setup_target_slack 0.03

proc drc_count {f} {
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {[string match "*No DRC violations were found*" $txt]} { return 0 }
    if {[regexp {Total Violations\s*:\s*(\d+)} $txt -> n]} { return $n }
    return -1
}

#---------------- signoff RC (same as 08q_quantus.tcl) ---------------------------
set_db extract_rc_engine post_route
set_db extract_rc_effort_level signoff
set_db extract_rc_coupled true
set_db extract_rc_lef_tech_file_map [file join $V2 qrc_layer.map]
time_design -post_route -expanded_views -report_dir [file join $R before] -report_prefix sa_06s_before
time_design -post_route -hold -expanded_views -report_dir [file join $R before] -report_prefix sa_06s_before

#---------------- setup + hold opt -----------------------------------------------
opt_design -post_route -setup -hold -report_dir [file join $R opt] -report_prefix sa_06s

#---------------- DRC clean-up + checks ------------------------------------------
for {set i 1} {$i <= 3} {incr i} {
    set f [file join $R drc_eco_$i.rpt]
    check_drc -limit 100000 -out_file $f
    set n [drc_count $f]
    puts "DRC_ECO_PASS $i before = $n"
    if {$n == 0} break
    route_eco -fix_drc
}
check_drc -limit 100000 -out_file [file join $R drc.rpt]
check_connectivity -type regular -out_file [file join $R connectivity.rpt]
check_antenna -out_file [file join $R antenna.rpt]
check_place [file join $R check_place.rpt]
puts "ROUTE_INSTS = [llength [get_db insts]]"
write_db $DB(route)                                  ;# before the reports (L-33)
time_design -post_route -expanded_views -drv_report -report_dir [file join $R after] -report_prefix sa_06s_after
time_design -post_route -hold -expanded_views -report_dir [file join $R after] -report_prefix sa_06s_after

#---------------- gate ---------------------------------------------------------
set nd [drc_count [file join $R drc.rpt]]
set fh [open [file join $R connectivity.rpt] r]; set ct [read $fh]; close $fh
set no [expr {[string match "*Found no problems or warnings*" $ct] ? 0 : 1}]
set fh [open [file join $R antenna.rpt] r]; set at [read $fh]; close $fh
set na 0; regexp {Total number of process antenna violations:\s*(\d+)} $at -> na
set n_inv6 [llength [get_db insts -if {.base_cell.name == INVX6LVT}]]
puts "SIGNOFF_OPT_GATE drc=$nd conn_problems=$no antenna=$na invx6lvt=$n_inv6"
if {$nd != 0 || $no != 0 || $na != 0 || $n_inv6 != 0} { error "06s_signoff_opt gate failed" }
puts "STAGE_06s_SIGNOFF_OPT_DONE"
