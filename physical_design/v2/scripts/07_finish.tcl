#=============================================================================
# 07_finish.tcl - sa_top v2: fillers, signoff checks, reports, exports (S5g)
# Based on v1 07_finish.tcl (Assura/PVS DRC + LVS clean in v1), changes:
#   - VT=multi: GDS merge of gsclib045 + _lvt + _hvt, OAI32X1* check on all Vt
#   - check_antenna (check_process_antenna has no help entry in 23.11)
#   - check_metal_density (innovus-block ch14), gates on DRC/opens/antenna/PG
# Output: results/sa_07_final.enc, netlists, SDF, SPEF, GDS; reports/finish/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
# -lef_files: DBs written before L-43 carry the PDK LVT/HVT FOREIGN
read_db $DB(route) -lef_files [lef_list]
apply_dont_use
set R [file join $RPT finish]
file mkdir $R

#---------------- fillers (v1 command) ----------------------------------------
# DECAP first: FILL* has no Oxide, PVS OXIDE.D.1/D.2 failed at 19.3 % (> 30 %
# full chip, > 25 % per 300 um window); DECAP2 is ~60 % Oxide. Only DECAP2:
# DECAP3..10 give Innovus Metal1 EndOfLine errors inside the cell (5568 in
# the first try), DECAP2 none. DECAP2 has Metal1 inside the cell, the signal
# Metal1 routed before it gave 42047 shorts (-doDRC does not see them): every
# DECAP2 with a signal Metal1 wire within 0.1 um of its box is deleted
# (probe decap_probe3.tcl: 20388 of 245830, check_drc 0). Second pass: FILL*.
eval_legacy { addFiller -cell DECAP2 -prefix DECAP -doDRC -fitGap -markFixed }
set bad {}
foreach d [get_db insts -if {.base_cell.name == DECAP2}] {
    lassign [lindex [get_db $d .bbox] 0] x0 y0 x1 y1
    foreach w [get_obj_in_area -areas [list [expr {$x0-0.1}] [expr {$y0-0.1}] [expr {$x1+0.1}] [expr {$y1+0.1}]] -obj_type wire] {
        if {[get_db $w .layer.name] eq "Metal1"} { lappend bad [get_db $d .name]; break }
    }
}
puts "DECAP_M1_CONFLICT = [llength $bad]"
if {$bad ne {}} { delete_inst -inst $bad }
# a DECAP2 abutting a std cell puts N+ and P+ active < 0.1 um apart across
# the cell edge (PVS OXIDE.SP.3, 1000+ with NAND2X1*, INVX*, AOI21X1*, ...;
# none between two DECAP2): only DECAP2 with DECAP2 / empty on both sides stay
set bad {}
foreach d [get_db insts -if {.base_cell.name == DECAP2}] {
    lassign [lindex [get_db $d .bbox] 0] x0 y0 x1 y1
    set yc [expr {($y0 + $y1) / 2.0}]
    foreach a [list [list [expr {$x0-0.01}] $yc [expr {$x0-0.005}] [expr {$yc+0.005}]] \
                    [list [expr {$x1+0.005}] $yc [expr {$x1+0.01}] [expr {$yc+0.005}]]] {
        set nb [get_obj_in_area -areas $a -obj_type inst]
        if {$nb ne "" && [get_db [lindex $nb 0] .base_cell.name] ne "DECAP2"} { lappend bad [get_db $d .name]; break }
    }
}
puts "DECAP_STDCELL_ABUT = [llength $bad]"
if {$bad ne {}} { delete_inst -inst $bad }
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
connect_global_net VDD -type pg_pin -pin_base_name VDD -inst_base_name *
connect_global_net VSS -type pg_pin -pin_base_name VSS -inst_base_name *
puts "DECAPS = [llength [get_db insts -if {.base_cell.name == DECAP*}]]"
# a FILL1 between two LVT (HVT) cells becomes FILL1LVT (FILL1HVT): same size,
# no pins, the implant of both neighbours is then continuous (L-44)
if {$::env(VT) eq "multi"} {
    set gaps [vt_fill1_gaps]
    foreach vt {LVT HVT} {
        set fl [dict get $gaps $vt]
        puts "VT_FILL1_SWAP $vt = [llength $fl]"
        if {$fl ne {}} {
            # addFiller -markFixed: eco_update_cell skips fixed insts (IMPOPT-3585)
            set fi [get_db insts $fl]
            set_db $fi .place_status placed
            # same size: no legalisation (else IMPSP-2002 per inst at 100 % density)
            set_db eco_refine_place false
            # filler has no function: equivalence check refuses it (IMPOPT-3750)
            set_db eco_check_logical_equivalence false
            eco_update_cell -insts $fl -cells FILL1$vt
            set_db eco_check_logical_equivalence true
            set_db $fi .place_status fixed
        }
    }
}
check_filler -out_file [file join $R check_filler.rpt]
puts "FILLERS = [llength [get_db insts FILLER*]]"
set vt_gaps 0
if {$::env(VT) eq "multi"} {
    set gaps [vt_fill1_gaps]
    set vt_gaps [expr {[llength [dict get $gaps LVT]] + [llength [dict get $gaps HVT]]}]
}
puts "VT_FILL1_GAPS_LEFT = $vt_gaps"

#---------------- physical checks ---------------------------------------------
check_drc -limit 100000 -out_file [file join $R drc.rpt]
check_connectivity -type regular -out_file [file join $R connectivity.rpt]
check_connectivity -type special -nets {VDD VSS} -check_pg_ports -out_file [file join $R pg_connectivity.rpt]
check_antenna -out_file [file join $R antenna.rpt]
check_place [file join $R check_place.rpt]
check_metal_density -report [file join $R metal_density.rpt]
set n_bad [llength [get_db insts -if {.base_cell.name == OAI32X1 || .base_cell.name == OAI32X1LVT || .base_cell.name == OAI32X1HVT}]]
puts "OAI32X1_INSTANCES = $n_bad"
set n_inv6 [llength [get_db insts -if {.base_cell.name == INVX6LVT}]]
puts "INVX6LVT_INSTANCES = $n_inv6"
# LVT/HVT cells must point to their own GDS structure (L-43)
set n_for 0
foreach b [get_db base_cells *VT] { if {[get_db $b .foreign_cells.name] ne [get_db $b .name]} { incr n_for } }
puts "FOREIGN_MISMATCH = $n_for"

#---------------- statistics --------------------------------------------------
set n 0; set a 0.0; set nl 0; set nh 0; set ns 0
foreach c [get_db insts .base_cell.name] ar [get_db insts .area] {
    if {[string match FILL* $c] || [string match DECAP* $c]} continue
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
puts "FINISH_GATE drc=$nd conn_problems=$no pg_problems=$np antenna=$na oai32x1=$n_bad invx6lvt=$n_inv6 foreign=$n_for vt_fill1_gaps=$vt_gaps"
if {$nd != 0 || $no != 0 || $np != 0 || $na != 0 || $n_bad != 0 || $n_inv6 != 0 || $n_for != 0 || $vt_gaps != 0} { error "07_finish gate failed" }
puts "STAGE_07_FINISH_DONE"
