#=============================================================================
# 07s_stream.tcl - GDS stream-out again with the FOREIGN-fixed LVT/HVT LEF (L-43)
#
# Runs made before L-43 read gsclib045_{lvt,hvt}_macro.lef from the PDK, where
# every macro has "FOREIGN <svt name> 0 0 ;". write_stream wrote each LVT/HVT
# cell as a wrapper (SREF to the SVT cell) and the GDS lost the Vt layers.
# foreign_cells is read-only in the DB (IMPDBTCL-252), so the final DB is read
# with -lef_files = the v2_libs copies (make_mvt_libs.sh). Placement, routing
# and fillers are the DB's own: only the stream-out is redone.
# in : results/sa_07_final.enc, physical_design/v2_libs/gsclib045_*_macro.lef
# out: results/sa_top_final.gds (old one kept as sa_top_final_l43.gds),
#      reports/finish/streamout_07s.rpt
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set lefs [lef_list]
puts "LEFS: $lefs"
read_db $DB(final) -lef_files $lefs
set R [file join $RPT finish]

# every LVT/HVT base cell must now point to its own GDS structure
set n 0; set tot 0
foreach b [get_db base_cells *VT] {
    incr tot
    if {[get_db $b .foreign_cells.name] ne [get_db $b .name]} { incr n }
}
puts "FOREIGN_MISMATCH = $n of $tot"
if {$n != 0} { error "07s_stream: $n LVT/HVT cells still have a foreign SVT name" }

set out [file join $RES sa_top_final.gds]
if {[file exists $out] && ![file exists [file join $RES sa_top_final_l43.gds]]} {
    file rename $out [file join $RES sa_top_final_l43.gds]
}
set gsc [file dirname [file dirname $::env(STD_GDS)]]
set gds [list $::env(STD_GDS)]
foreach v {lvt hvt} { lappend gds [file join [file dirname $gsc] gsclib045_$v gds gsclib045_$v.gds] }
puts "GDS_MERGE = $gds"
write_stream $out \
    -map_file [file join $PD config streamOut_gpdk045_assura_lvs.map] \
    -merge $gds -mode all -unit 2000 -structure_name $DESIGN \
    -report_file [file join $R streamout_07s.rpt]
puts "STAGE_07s_STREAM_DONE"
