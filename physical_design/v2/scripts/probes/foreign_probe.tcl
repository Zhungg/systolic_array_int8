#=============================================================================
# foreign_probe.tcl - LVT/HVT base cells: FOREIGN name in the DB (L-43 probe)
# gsclib045_{lvt,hvt}_macro.lef: "MACRO INVX1LVT ... FOREIGN INVX1 0 0 ;"
# write_stream writes INVX1LVT as a wrapper (SREF INVX1), the merged real
# INVX1LVT from gsclib045_lvt.gds is a duplicate (IMPOGDS-4003) and is dropped
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final)
set bc [get_db base_cells INVX1LVT]
puts "FP_VAL [get_db $bc .foreign_cells]"
set fc [get_db $bc .foreign_cells]
puts "FP_FC_ATTRS_BEGIN"; catch {help foreign_cell} m; puts $m; puts "FP_FC_ATTRS_END"
puts "FP_FC_DUMP [get_db $fc .*]"
puts "FP_BC_HELP_BEGIN"; catch {help base_cell foreign_cells} m; puts $m; puts "FP_BC_HELP_END"
catch {set_db $fc .name INVX1LVT} m; puts "FP_SET_NAME $m"
puts "FP_AFTER [get_db $bc .foreign_cells] / INVX1 [get_db [get_db base_cells INVX1] .foreign_cells]"
set n 0
foreach b [get_db base_cells *VT] { set f [get_db $b .foreign_cells.name]; if {$f ne [get_db $b .name]} { incr n } }
puts "FP_MISMATCH_COUNT $n of [llength [get_db base_cells *VT]]"
exit
