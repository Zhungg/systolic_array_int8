# via_probe2.tcl - via masters (cut count) at the first PVS via-stack points (probe)
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final)
set fh [open $::env(PTS) r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
foreach n {CTS_2 u_core/CTS_18} { catch {puts "NET $n rule=[get_db net:$n .route_rule.name]"} }
foreach l [lrange $pts 0 5] {
    lassign $l rule x y
    set box [list [expr {$x-0.3}] [expr {$y-0.3}] [expr {$x+0.4}] [expr {$y+0.4}]]
    puts "PT $rule $x $y"
    foreach v [get_obj_in_area -areas $box -obj_type via] {
        puts "   VIA [get_db $v .net.name] [get_db $v .via_def.name] [get_db $v .location] [get_db $v .status]"
    }
}
puts "VIA_PROBE2_DONE"
