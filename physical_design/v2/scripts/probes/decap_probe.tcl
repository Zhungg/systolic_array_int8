# decap_probe.tcl - Innovus DRC of DECAP fillers (EndOfLine Metal1), oxide fill L-45. DB not written.
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
set fh [open [file join $RPT finish drc.rpt] r]; set t [read $fh]; close $fh
array set self {}; array set wire {}; array set any {}
foreach line [split $t "\n"] {
    if {![regexp {^EndOfLine:.*Cell (FILLER_\S+)} $line -> f]} continue
    set c [get_db inst:$f .base_cell.name]
    incr any($c)
    if {[regexp {Pin of Cell (\S+) & Pin of Cell (\S+) } $line -> a b] && $a eq $b} { incr self($c) } else { incr wire($c) }
}
foreach c [lsort [array names any]] {
    puts "DECAP_DRC $c total=$any($c) self=[expr {[info exists self($c)] ? $self($c) : 0}] wire=[expr {[info exists wire($c)] ? $wire($c) : 0}] insts=[llength [get_db insts -if {.base_cell.name == $c}]]"
}
foreach c {DECAP2 DECAP3 DECAP4 DECAP5 DECAP6 DECAP7 DECAP8 DECAP9 DECAP10} {
    puts "DECAP_COUNT $c [llength [get_db insts -if {.base_cell.name == $c}]]"
}
# one DECAP alone: check_drc on its box
set d [lindex [get_db insts -if {.base_cell.name == DECAP10}] 0]
puts "DECAP10_PINS [get_db $d .base_cell.base_pins.name] pg=[get_db $d .base_cell.pg_base_pins.name]"
puts "DECAP_PROBE_DONE"
