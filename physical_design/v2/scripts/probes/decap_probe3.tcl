# decap_probe3.tcl - DECAP2 after route, delete every DECAP2 with a signal
# Metal1 wire within 0.1 um of its box, FILL pass, check_drc (oxide fill L-45). DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route) -lef_files [lef_list]
apply_dont_use
set R [file join $RPT probe_decap]; file mkdir $R
proc drc_types {f} {
    set fh [open $f r]; set t [read $fh]; close $fh
    set nv 0; regexp {Total Violations\s*:\s*(\d+)} $t -> nv
    puts "DRC_TOTAL $nv"
    array set ty {}
    foreach l [split $t "\n"] {
        if {![regexp {^[A-Za-z]+: [(]} $l]} continue
        regsub -all {Cell [^ ]+} $l {Cell X} l
        regsub -all {Net [^ ]+} $l {Net X} l
        incr ty($l)
    }
    foreach l [array names ty] { puts "DRC_LEFT $ty($l) $l" }
}
eval_legacy { addFiller -cell DECAP2 -prefix DECAP -doDRC -fitGap -markFixed }
set dc [get_db insts -if {.base_cell.name == DECAP2}]
puts "DECAP_ADDED [llength $dc]"
set bad {}
foreach d $dc {
    lassign [lindex [get_db $d .bbox] 0] x0 y0 x1 y1
    set box [list [expr {$x0-0.1}] [expr {$y0-0.1}] [expr {$x1+0.1}] [expr {$y1+0.1}]]
    foreach w [get_obj_in_area -areas $box -obj_type wire] {
        if {[get_db $w .layer.name] eq "Metal1"} { lappend bad [get_db $d .name]; break }
    }
}
puts "DECAP_M1_CONFLICT [llength $bad]"
if {$bad ne {}} { delete_inst -inst $bad }
check_drc -limit 1000000 -out_file [file join $R drc_geo.rpt]
drc_types [file join $R drc_geo.rpt]
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
check_drc -limit 1000000 -out_file [file join $R drc_geo_fill.rpt]
drc_types [file join $R drc_geo_fill.rpt]
set n [llength [get_db insts -if {.base_cell.name == DECAP2}]]
puts "DECAP_KEPT $n oxide_est_um2=[format %.0f [expr {$n * 0.4096}]]"
puts "DECAP_PROBE3_DONE"
