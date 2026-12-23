#=============================================================================
# fp_review.tcl - floorplan review before the power grid (S5b checks)
#   reads results/sa_02_floorplan.enc, writes reports/fp_review/ and a
#   separate trial database results/trial_place.enc (stage DBs untouched)
#   1. pins: name, layer, location -> pins.txt (order / side analysis offline)
#   2. rows: count, orientation, coverage of the core
#   3. trial placement (place_design, no optimisation) + check_place
#   4. early global route + congestion (hotspot, 3d)
#   5. timing with placed cells and pins (time_design -pre_cts, ideal clocks)
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(fp)
apply_dont_use
set R [file join $RPT fp_review]
file mkdir $R

#---------------- 1. pins ------------------------------------------------------
set fh [open [file join $R pins.txt] w]
foreach p [get_db ports] {
    if {[catch {set loc [join [get_db $p .location]]} e]} { set loc "NA NA" }
    if {[catch {set lay [get_db $p .layer.name]} e]} { set lay NA }
    puts $fh "[get_db $p .name] $lay [lindex $loc 0] [lindex $loc 1]"
}
close $fh
puts "PINS_DUMPED = [llength [get_db ports]]"

#---------------- 2. rows ------------------------------------------------------
set rows [get_db rows]
puts "ROWS = [llength $rows]"
if {[catch {puts "ROW_ORIENT = [lsort -unique [get_db $rows .orient]]"} e]} { puts "NOTE row orient: $e" }
if {[catch {puts "ROW_SITE = [lsort -unique [get_db $rows .site.name]]"} e]} { puts "NOTE row site: $e" }
if {[catch {
    set ys {}; set x0 {}; set x1 {}
    foreach r $rows {
        set b [join [get_db $r .rect]]
        lappend ys [lindex $b 1] [lindex $b 3]; lappend x0 [lindex $b 0]; lappend x1 [lindex $b 2]
    }
    puts "ROW_SPAN x [tcl::mathfunc::min {*}$x0] .. [tcl::mathfunc::max {*}$x1]  y [tcl::mathfunc::min {*}$ys] .. [tcl::mathfunc::max {*}$ys]"
} e]} { puts "NOTE row span: $e" }
puts "CORE_BBOX = [get_db current_design .core_bbox]"
if {[catch {puts "SITE_SIZE = [get_db [get_db sites CoreSite] .size]"} e]} { puts "NOTE site: $e" }

#---------------- 3. trial placement -------------------------------------------
# scan chains must be known before placement (IMPSP-9099 otherwise, as v1 04_place)
read_def $SCANDEF
puts "SCAN_CHAINS = [llength [get_db scan_chains]]"
place_design
check_place [file join $R check_place.rpt]
puts "TRIAL_PLACED = [llength [get_db insts -if {.place_status == placed}]] / [llength [get_db insts]]"

#---------------- 4. early global route + congestion --------------------------
route_early_global
report_congestion -hotspot > [file join $R congestion_hotspot.rpt]
report_congestion -3d      > [file join $R congestion_3d.rpt]

#---------------- 5. timing with placement (ideal clocks) ----------------------
time_design -pre_cts -path_report -slack_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_trial
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R recovery.rpt]
# I/O paths: the pins are now at their final location
report_timing -from [all_inputs]  -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R in2reg.rpt]
report_timing -to   [all_outputs] -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R reg2out.rpt]

write_db [file join $RES trial_place.enc]
puts "FP_REVIEW_DONE"
