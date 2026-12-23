#=============================================================================
# 04_place.tcl - sa_top v2 placement + pre-CTS optimisation (S5d)
#
# Plan agreed 2026-12-24 (innovus-block ch06/ch07/ch09/ch10 vs v1 04_place):
#   - scan DEF before placement (IMPSP-9099), scan reorder by place_opt_design
#     (default); 9 chains, one clock domain each -> no lockup latch needed
#   - basic path groups, reg2reg weight 2 / effort high, reg2cgate weight 1
#   - early clock flow NOT here: needs the CTS spec, comes with S5e
#   - place_opt_design, then check_place -> place_detail -> check_place gate
#     (L-32: place_opt_design can end with overlapping cells)
#   - TIEHI/TIELO for constant pins (IMPVFC-96 in 03_power), as v1
#   - RC factor check (ch09), congestion overflow + 3D hotspot, density map,
#     setup and hold pre-CTS on all views, recovery/removal
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(pwr)
apply_dont_use
set R [file join $RPT place]
file mkdir $R

# check_place verdict from its report: number of violating instances
proc place_viol {f} {
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {[regexp {Total instances with placement violations:\s*(\d+)} $txt -> n]} { return $n }
    return 0
}

#---------------- 1. scan chains ---------------------------------------------
read_def $SCANDEF
# chain count: trace_scan ("Successfully traced 9 scan chains"); get_db scan_chains returns 0 here
trace_scan -verbose true

#---------------- 2. path groups (ch10) --------------------------------------
create_basic_path_groups -expanded
report_path_groups > [file join $R path_groups.rpt]
set_path_group_options reg2reg   -effort_level high -weight 2
set_path_group_options reg2cgate -weight 1
report_path_groups > [file join $R path_groups_set.rpt]

#---------------- 3. RC factors (ch09) + place_opt_design --------------------
# factors from the first 04 run (report_rc_factors vs IQuantus high)
source [file join $V2 scripts rc_factors_pre_route.tcl]
foreach rc [get_db rc_corners] {
    if {[catch {puts "RC_FACTOR [get_db $rc .name] cap=[get_db $rc .pre_route_cap] res=[get_db $rc .pre_route_res]"} e]} { puts "NOTE rc attr: $e" }
}
place_opt_design -report_dir [file join $R place_opt] -report_prefix sa_place_opt

set f0 [file join $R check_place_after_placeopt.rpt]
check_place $f0
puts "CHECK_PLACE_AFTER_PLACEOPT = [place_viol $f0]"

#---------------- 4. tie cells + legalisation gate (L-32) --------------------
add_tieoffs -lib_cell {TIEHI TIELO}
puts "TIE_CELLS = [llength [get_db insts -if {.base_cell.name == TIEHI || .base_cell.name == TIELO}]]"
place_detail
set f1 [file join $R check_place.rpt]
check_place $f1
set nv [place_viol $f1]
puts "CHECK_PLACE_FINAL = $nv"
if {$nv > 0} { error "04_place: $nv placement violations after place_detail" }
puts "PLACE_INSTS = [llength [get_db insts]]"
# DB first: the reports below do not change the design (first run lost the
# placement when a report errored out, L-33)
write_db $DB(place)

#---------------- 5. scan after reorder --------------------------------------
trace_scan -verbose false
write_def_by_section [file join $R scan_reordered.def] -scan_chains -no_nets -no_comp

#---------------- 6. RC factors (ch09), congestion, density ------------------
# residual check with the factors applied
if {[catch {report_rc_factors -pre_route true -reference high -out_file [file join $R rc_factors_check.tcl]} e]} {
    puts "NOTE report_rc_factors: $e"
}
report_congestion -overflow    > [file join $R congestion_overflow.rpt]
report_congestion -3d -hotspot > [file join $R congestion_3d.rpt]
report_density_map -grid_length 10 -threshold 0.75 > [file join $R density_map.rpt]
check_floorplan -report_density -out_file [file join $R check_floorplan.rpt]

#---------------- 7. timing, all views ---------------------------------------
time_design -pre_cts -expanded_views -path_report -slack_report -drv_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_place
time_design -pre_cts -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_place
# setup only: setup+hold together needs simultaneous mode (TCLCMD-1130);
# hold per view is in timing/sa_place_hold.summary.gz. Removal is a hold-mode
# check (TCLCMD-1045): recheck after CTS when the reset tree is clocked.
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 > [file join $R recovery.rpt]
report_timing -from [all_inputs]  -max_paths 3 > [file join $R in2reg.rpt]
report_timing -to   [all_outputs] -max_paths 3 > [file join $R reg2out.rpt]
puts "STAGE_04_PLACE_DONE"
