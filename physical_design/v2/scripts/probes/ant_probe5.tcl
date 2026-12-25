# ant_probe5.tcl - load cells of the nets PVS flags for antenna (diagnosis, L-41)
# in: pvs/ant/ant_pts.txt (rule x y, um). DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
set fh [open [file join $RUN pvs ant ant_pts.txt] r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
array set hist {}; array set rnets {}
foreach l $pts {
    lassign $l rule x y
    regexp {\.(M|V)(\d+)$} $rule -> t k
    set lay [expr {$t eq "M" ? "Metal$k" : "Metal[expr {$k+1}]"}]
    set box [list [expr {$x-0.02}] [expr {$y-0.02}] [expr {$x+0.02}] [expr {$y+0.02}]]
    set ns {}
    foreach w [get_obj_in_area -areas $box -obj_type wire] {
        if {[get_db $w .layer.name] eq $lay} { lappend ns [get_db $w .net.name] }
    }
    set ns [lsort -unique $ns]
    puts "PT $rule $x $y $lay nets=$ns"
    foreach n $ns { lappend rnets($n) $rule }
}
foreach n [lsort [array names rnets]] {
    set lc {}
    foreach t [get_db net:$n .loads] { lappend lc [get_db $t .inst.base_cell.name]/[get_db $t .base_name] }
    set dc {}
    foreach t [get_db net:$n .drivers] { catch {lappend dc [get_db $t .inst.base_cell.name]/[get_db $t .base_name]} }
    puts "NET $n rules=[lsort -unique $rnets($n)] clock=[get_db net:$n .is_clock] drv=$dc nload=[llength $lc] loads=[lrange [lsort -unique $lc] 0 5]"
    foreach c [lsort -unique $lc] { incr hist($c) }
}
foreach c [lsort [array names hist]] { puts "LOADCELL $c $hist($c)" }
puts "ANT_PROBE5_DONE nets=[array size rnets]"
