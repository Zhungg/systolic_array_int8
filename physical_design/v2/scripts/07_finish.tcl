#=============================================================================
# 07_finish.tcl - sa_top v2: fillers, signoff checks, reports, exports (S5g)
# Based on v1 07_finish.tcl (Assura/PVS DRC + LVS clean in v1), changes:
#   - VT=multi: GDS merge of gsclib045 + _lvt + _hvt, OAI32X1* check on all Vt
#   - check_antenna (check_process_antenna has no help entry in 23.11)
#   - check_metal_density (innovus-block ch14), gates on DRC/opens/antenna/PG
# Output: results/sa_07_final.enc, netlists, SDF, SPEF, GDS; reports/finish/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route)
apply_dont_use
set R [file join $RPT finish]
file mkdir $R

#---------------- fillers (v1 command) ----------------------------------------
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
check_filler -out_file [file join $R check_filler.rpt]
puts "FILLERS = [llength [get_db insts FILLER*]]"

#---------------- physical checks ---------------------------------------------
check_drc -limit 100000 -out_file [file join $R drc.rpt]
check_connectivity -type regular -out_file [file join $R connectivity.rpt]
check_connectivity -type special -nets {VDD VSS} -check_pg_ports -out_file [file join $R pg_connectivity.rpt]
check_antenna -out_file [file join $R antenna.rpt]
check_place [file join $R check_place.rpt]
check_metal_density -report [file join $R metal_density.rpt]
set n_bad [llength [get_db insts -if {.base_cell.name == OAI32X1 || .base_cell.name == OAI32X1LVT || .base_cell.name == OAI32X1HVT}]]
puts "OAI32X1_INSTANCES = $n_bad"

#---------------- statistics --------------------------------------------------
set n 0; set a 0.0; set nl 0; set nh 0; set ns 0
foreach c [get_db insts .base_cell.name] ar [get_db insts .area] {
    if {[string match FILL* $c]} continue
    incr n; set a [expr {$a + $ar}]
    if {[string match *LVT $c]} { incr nl } elseif {[string match *HVT $c]} { incr nh } else { incr ns }
}
puts "STD_CELLS = $n  AREA = [format %.3f $a] um2  VT_MIX svt=$ns lvt=$nl hvt=$nh"
puts "DIE_BBOX = [lrange [join [get_db current_design .bbox]] 0 3]"
report_route -summary > [file join $R route_summary.rpt]
report_clock_trees -summary -out_file [file join $R clock_trees_summary.rpt]
report_skew_groups -out_file [file join $R skew_groups.rpt]

#---------------- DB + exports (before the timing reports, L-33) ---------------
write_db $DB(final)
# plain netlist (GLS, LEC) and PG netlist for LVS (v1: the PG netlist from
# saveNetlist -phys -includePowerGround is the one that matched in LVS)
eval_legacy "saveNetlist $RES/sa_top_postroute.v"
eval_legacy "saveNetlist -phys -includePowerGround $RES/sa_top_postroute_pg.v"
# one view per SDF file (v1: mixed views gave zero triplets in GLS)
foreach {tag view} {slow FUNC_SETUP_VIEW fast FUNC_HOLD_VIEW} {
    write_sdf $RES/sa_top_postroute_${tag}.sdf -max_view $view -min_view $view -typical_view $view \
        -target_application verilog -interconnect all -recompute_delay_calc
}
write_parasitics -spef_file $RES/sa_top_postroute.spef
set gsc [file dirname [file dirname $::env(STD_GDS)]]
set gds [list $::env(STD_GDS)]
if {$::env(VT) eq "multi"} {
    foreach v {lvt hvt} { lappend gds [file join [file dirname $gsc] gsclib045_$v gds gsclib045_$v.gds] }
}
puts "GDS_MERGE = $gds"
write_stream [file join $RES sa_top_final.gds] \
    -map_file [file join $PD config streamOut_gpdk045_assura_lvs.map] \
    -merge $gds -mode all -unit 2000 -structure_name $DESIGN \
    -report_file [file join $R streamout.rpt]

#---------------- signoff-style timing + power --------------------------------
time_design -post_route -expanded_views -path_report -slack_report -drv_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_final
time_design -post_route -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_final
report_power -view FUNC_SETUP_VIEW -out_file [file join $R power_func.rpt]
report_power -view FUNC_SETUP_VIEW -clock_network all -out_file [file join $R power_clock.rpt]
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary -checks {setup hold drv clock} -expand_views > [file join $R timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 > [file join $R recovery.rpt]
report_timing -check_type removal  -max_paths 3 > [file join $R removal.rpt]

#---------------- gate --------------------------------------------------------
proc rd {f} { set fh [open $f r]; set t [read $fh]; close $fh; return $t }
set t [rd [file join $R drc.rpt]]
set nd 0; if {![string match "*No DRC violations were found*" $t]} { regexp {Total Violations\s*:\s*(\d+)} $t -> nd }
set no [expr {[string match "*Found no problems or warnings*" [rd [file join $R connectivity.rpt]]] ? 0 : 1}]
set np [expr {[string match "*Found no problems or warnings*" [rd [file join $R pg_connectivity.rpt]]] ? 0 : 1}]
set na 0; regexp {Total number of process antenna violations:\s*(\d+)} [rd [file join $R antenna.rpt]] -> na
puts "FINISH_GATE drc=$nd conn_problems=$no pg_problems=$np antenna=$na oai32x1=$n_bad"
if {$nd != 0 || $no != 0 || $np != 0 || $na != 0 || $n_bad != 0} { error "07_finish gate failed" }
puts "STAGE_07_FINISH_DONE"
