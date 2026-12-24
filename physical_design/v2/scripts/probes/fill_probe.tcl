# fill_probe.tcl - test FILL1 -> FILL1LVT/HVT swap on 5 gap fillers (L-44), DB not written
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
set gaps [vt_fill1_gaps]
foreach vt {LVT HVT} {
    set fl [lrange [dict get $gaps $vt] 0 4]
    puts "PROBE_GAPS $vt = [llength [dict get $gaps $vt]] test=$fl"
    set fi [get_db insts $fl]; set loc0 [get_db $fi .location]
    set_db eco_refine_place false
    set_db $fi .place_status placed
    set_db eco_check_logical_equivalence false
    eco_update_cell -insts $fl -cells FILL1$vt
    set_db eco_check_logical_equivalence true
    set_db $fi .place_status fixed
    puts "PROBE_AFTER $vt cells=[get_db [get_db insts $fl] .base_cell.name] status=[lsort -unique [get_db [get_db insts $fl] .place_status]] moved=[expr {$loc0 ne [get_db [get_db insts $fl] .location]}]"
}
puts "PROBE_DONE"
