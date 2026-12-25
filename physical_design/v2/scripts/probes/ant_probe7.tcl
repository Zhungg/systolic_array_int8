# ant_probe7.tcl - nets at the PVS antenna points left with the contact-based
# diode deck (pvs/ant_dbg/cont/pts.txt), diagnosis L-41. DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
set fh [open [file join $RUN pvs ant_dbg cont pts.txt] r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
array set rn {}
foreach l $pts {
    lassign $l rule x y
    regexp {\.M(\d+)$} $rule -> k
    set box [list [expr {$x-0.1}] [expr {$y-0.1}] [expr {$x+0.2}] [expr {$y+0.2}]]
    set ns {}
    foreach w [get_obj_in_area -areas $box -obj_type wire] {
        if {[get_db $w .layer.name] eq "Metal$k"} { lappend ns [get_db $w .net.name] }
    }
    set ns [lsort -unique $ns]
    puts "PT $rule $x $y nets=$ns"
    foreach n $ns { lappend rn($n) $rule }
}
foreach n [lsort [array names rn]] {
    set len {}
    foreach lay {Metal2 Metal3 Metal4 Metal5 Metal6 Metal7} {
        set s 0.0
        foreach w [get_db net:$n .wires -if {.layer.name == $lay}] { set s [expr {$s + [get_db $w .length]}] }
        if {$s > 0} { lappend len "$lay=[format %.1f $s]" }
    }
    set d [get_db net:$n .drivers]; set l [get_db net:$n .loads]
    puts "NET $n rules=[lsort -unique $rn($n)] drv=[get_db $d .name]([get_db $d .inst.base_cell.name]) loads=[llength $l] [get_db $l .name]([get_db $l .inst.base_cell.name]) clock=[get_db net:$n .is_clock] len=$len"
}
puts "NETS [array size rn]"
help eco_add_repeater
puts "ANT_PROBE7_DONE"
