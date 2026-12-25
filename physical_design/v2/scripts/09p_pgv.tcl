#=============================================================================
# 09p_pgv.tcl - Voltus power-grid view (PGV) libraries for sa_top v2 (S7a)
#   1. techonly PGV (required by rail analysis): tech LEF + cell LEF, rcworst
#      qrcTechFile, LEF->QRC layer map (voltus/lefdef.layermap)
#   2. stdcell PGV (SPICE characterised) for the cells used in the final DB:
#      subckts from the PDK CDL (gsclib045 / _lvt / _hvt; the CDL has the
#      Vt suffix in the subckt names, as the DB), Spectre models gpdk045.scs
#      section tt. Same voltage / temperature as the setup corner (0.9 V, 125 C).
#   FILL* = filler cells (no device), DECAP2 = decap cell.
# in : results/sa_07_final.enc
# out: voltus/pgv/{techonly,stdcells}/*.cl, reports/voltus/pgv/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts voltus_common.tcl]
set R [file join $RPT voltus pgv]
file mkdir $R $PGV
read_db $DB(final)

#---------------- cells used in the design ----------------------------------------
set cells [lsort -unique [get_db insts .base_cell.name]]
set fo [open [file join $PGV cells.txt] w]; puts $fo [join $cells "\n"]; close $fo
puts "PGV_CELLS = [llength $cells]"

set lmap [file join $V2 voltus lefdef.layermap]
set G $::env(GPDK)
set GSC [file dirname $::env(GSCLIB)]
set cdl [list $::env(STD_CDL)]
if {$::env(VT) eq "multi"} {
    foreach v {lvt hvt} { lappend cdl [file join $GSC gsclib045_$v cdl gsclib045_$v.cdl] }
}
puts "PGV_CDL = $cdl"

#---------------- 1. techonly -------------------------------------------------------
set_pg_library_mode -cell_type techonly -extraction_tech_file $::env(QRC_RCWORST) \
    -lef_layer_map $lmap -power_pins {VDD 0.9} -ground_pins VSS \
    -filler_cells {FILL*} -decap_cells {DECAP2} -temperature 125
write_pg_library -out_dir [file join $PGV techonly]

#---------------- 2. stdcells -------------------------------------------------------
set_pg_library_mode -cell_type stdcells -extraction_tech_file $::env(QRC_RCWORST) \
    -lef_layer_map $lmap -power_pins {VDD 0.9} -ground_pins VSS \
    -filler_cells {FILL*} -decap_cells {DECAP2} -temperature 125 \
    -cells_file [file join $PGV cells.txt] \
    -spice_subckts $cdl \
    -spice_models [list [file join $G models spectre gpdk045.scs]] -spice_corners {tt}
write_pg_library -out_dir [file join $PGV stdcells]

#---------------- checks -------------------------------------------------------------
foreach lib {techonly stdcells} {
    set cl [concat [glob -nocomplain [file join $PGV $lib *.cl]] [glob -nocomplain [file join $PGV $lib * *.cl]]]
    puts "PGV_LIB $lib = $cl"
    if {$cl eq ""} { error "09p_pgv: no .cl written for $lib" }
    check_pg_library [lindex $cl 0] -summary -report -out_dir [file join $R $lib]
}
puts "STAGE_09p_PGV_DONE"
