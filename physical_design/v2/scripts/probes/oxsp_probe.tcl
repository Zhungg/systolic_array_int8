# oxsp_probe.tcl - cells at PVS OXIDE.SP.3 points (pvs/drc_prefill/oxsp_pts.txt: x y um), L-45. DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
set fh [open [file join $RUN pvs drc_prefill oxsp_pts.txt] r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
array set pair {}
set i 0
foreach l $pts {
    lassign $l x y
    set box [list [expr {$x-0.02}] [expr {$y-0.02}] [expr {$x+0.11}] [expr {$y+0.02}]]
    set cs {}
    foreach o [get_obj_in_area -areas $box -obj_type inst] { lappend cs [get_db $o .base_cell.name] }
    set k [join [lsort $cs] +]
    incr pair($k)
    if {$i < 8} {
        set d {}
        foreach o [get_obj_in_area -areas $box -obj_type inst] { lappend d "[get_db $o .name]([get_db $o .base_cell.name]) [lindex [get_db $o .bbox] 0] [get_db $o .orient]" }
        puts "PT $x $y $d"
    }
    incr i
}
foreach k [lsort [array names pair]] { puts "PAIR $pair($k) $k" }
puts "OXSP_PROBE_DONE points=$i"
