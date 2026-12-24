# via_probe.tcl - which nets own the PVS VIAk.X.3/X.4 single-cut stacks (probe)
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final)
set fh [open $::env(PTS) r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
array set cnt {}; array set cls {}; set noclk 0
set i 0
foreach l $pts {
    lassign $l rule x y
    set box [list [expr {$x-0.3}] [expr {$y-0.3}] [expr {$x+0.4}] [expr {$y+0.4}]]
    set nets {}
    foreach v [get_obj_in_area -areas $box -obj_type via] { lappend nets [get_db $v .net.name] }
    set nets [lsort -unique $nets]
    set hasclk 0
    foreach n $nets {
        set c [expr {[get_db net:$n .is_clock] ? "clock" : "signal"}]
        incr cls($c); if {$c eq "clock"} {set hasclk 1}
    }
    if {!$hasclk} { incr noclk }
    if {$i < 40} { puts "PT $rule $x $y nets=$nets" }
    incr i
}
foreach k [array names cls] { puts "CLASS $k $cls($k)" }
puts "POINTS [llength $pts] without_clock_net=$noclk"
puts "VIA_PROBE_DONE"
