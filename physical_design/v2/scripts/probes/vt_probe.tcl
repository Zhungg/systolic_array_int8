#=============================================================================
# vt_probe.tcl - PVS NLVT/NHVT/PLVT/PHVT .SP.1 and .X.2 points -> cells (L-44 probe)
# Nlvt/Nhvt of an LVT/HVT cell extends 0.06 um outside the cell edge. Two
# same-Vt cells with a 1-site (0.2 um) SVT FILL1 between them leave a 0.08 um
# implant gap (rule >= 0.12). Count such gaps in the DB and list the cells at
# the PVS points.
# in : results/sa_07_final.enc, pvs/drc_prefill/vt_pts.txt (rule x0 y0 x1 y1)
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final)
proc vt_of {c} {
    if {[string match *LVT $c]} { return LVT }
    if {[string match *HVT $c]} { return HVT }
    return SVT
}
set fh [open [file join $RUN pvs drc_prefill vt_pts.txt] r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
array set kind {}
set k 0
foreach l $pts {
    lassign $l rule x0 y0 x1 y1
    set box [list [expr {$x0-0.25}] [expr {$y0}] [expr {$x1+0.25}] [expr {$y1}]]
    set cs {}
    foreach i [get_obj_in_area -areas $box -obj_type inst] {
        lappend cs "[get_db $i .base_cell.name]@[get_db $i .location]/[get_db $i .orient]"
    }
    set sig [join [lsort [lmap c $cs {lindex [split $c @] 0}]] ,]
    incr kind($rule|$sig)
    if {[string match *X.2 $rule] || [incr k] <= 6} { puts "VTP $rule ($x0 $y0 $x1 $y1): $cs" }
}
foreach n [lsort [array names kind]] { if {$kind($n) >= 5 || [string match *X.2* $n]} { puts "VTK $kind($n) $n" } }
# FILL1 (SVT) whose left and right neighbours are the same non-SVT Vt
set gaps 0; set gl 0; set gh 0
foreach f [get_db insts -if {.base_cell.name == FILL1}] {
    set bx [get_db $f .bbox]; lassign [lindex $bx 0] x0 y0 x1 y1
    set yc [expr {($y0+$y1)/2.0}]
    set l [get_obj_in_area -areas [list [expr {$x0-0.01}] $yc [expr {$x0-0.005}] [expr {$yc+0.005}]] -obj_type inst]
    set r [get_obj_in_area -areas [list [expr {$x1+0.005}] $yc [expr {$x1+0.01}] [expr {$yc+0.005}]] -obj_type inst]
    if {$l eq "" || $r eq ""} continue
    set vl [vt_of [get_db [lindex $l 0] .base_cell.name]]; set vr [vt_of [get_db [lindex $r 0] .base_cell.name]]
    if {$vl eq $vr && $vl ne "SVT"} { incr gaps; if {$vl eq "LVT"} { incr gl } else { incr gh } }
}
puts "VT_GAPS FILL1 between same-Vt cells = $gaps (LVT $gl, HVT $gh) of [llength [get_db insts -if {.base_cell.name == FILL1}]] FILL1"
exit
