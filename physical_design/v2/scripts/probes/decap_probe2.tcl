# decap_probe2.tcl - DECAP2 after route, then delete the DECAPs with DRC (oxide fill L-45). DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route) -lef_files [lef_list]
apply_dont_use
set R [file join $RPT probe_decap]; file mkdir $R

proc drc_types {f} {
    set fh [open $f r]; set t [read $fh]; close $fh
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
puts "DECAP_ADDED [llength [get_db insts -if {.base_cell.name == DECAP2}]]"
for {set k 1} {$k <= 2} {incr k} {
    set f [file join $R drc_$k.rpt]
    check_drc -limit 1000000 -out_file $f
    set fh [open $f r]; set t [read $fh]; close $fh
    set bad {}
    foreach {all m} [regexp -all -inline {Cell (DECAP[^ ]+)} $t] { lappend bad $m }
    set bad [lsort -unique $bad]
    set nv 0; regexp {Total Violations\s*:\s*(\d+)} $t -> nv
    puts "DECAP_PASS $k drc=$nv bad_decaps=[llength $bad]"
    if {$k == 2} { drc_types $f }
    if {$bad eq {}} break
    delete_inst -inst $bad
}
# the FILL pass of 07 on the gaps left
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
set f [file join $R drc_fill.rpt]
check_drc -limit 1000000 -out_file $f
set fh [open $f r]; set t [read $fh]; close $fh
set nv 0; regexp {Total Violations\s*:\s*(\d+)} $t -> nv
puts "DECAP_AFTER_FILL drc=$nv"
drc_types $f
set n [llength [get_db insts -if {.base_cell.name == DECAP2}]]
puts "DECAP_KEPT $n oxide_est_um2=[format %.0f [expr {$n * 0.4096}]]"
puts "DECAP_PROBE2_DONE"
