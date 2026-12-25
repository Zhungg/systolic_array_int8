#=============================================================================
# 09d_dynamic.tcl - Voltus vectorless dynamic power + dynamic rail (S7d)
#   power : dynamic_vectorless, default activity (input 0.2, period = clk),
#           2 clock cycles, 10 ps resolution
#   rail  : dynamic hd with the 09p PGVs (decap DECAP2 in the stdcell PGV)
# in : results/sa_07_final.enc, results/spef (08q), voltus/pgv (09p)
# out: voltus/dynamic_power, voltus/dynamic_rail, reports/voltus/dynamic/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts voltus_common.tcl]
set R [file join $RPT voltus dynamic]
file mkdir $R
load_design
write_pads [file join $VD pads]
set T $::env(CLK_PERIOD)

#---------------- vectorless dynamic power ----------------------------------------
set_db power_method dynamic_vectorless
set_db power_view $VIEW
set_db power_output_dir [file join $VD dynamic_power]
set_default_switching_activity -input_activity 0.2 -period $T
propagate_activity
set_dynamic_power_simulation -period [expr {2 * $T}]ns -resolution 10ps
# dynamic power: -out_file is taken relative to power_output_dir (first run:
# the absolute path was appended to it); copy to $R afterwards
report_power -out_file power.rpt
file copy -force [file join $VD dynamic_power power.rpt] $R

#---------------- dynamic rail -------------------------------------------------------
set_rail_analysis_config -method dynamic -accuracy hd -analysis_view $VIEW \
    -power_grid_libraries [pgv_libs] -extraction_tech_file $::env(QRC_RCWORST) \
    -temperature $TEMP -voltage_source_search_distance 50
set_dynamic_rail_simulation -resolution 10
# current files: power_output_dir for dynamic power (rail_common looks in both)
rail_common [file join $VD pads] [list [file join $VD dynamic_power] $R] dynamic
report_rail -type domain -output_dir [file join $VD dynamic_rail] ALL
puts "STAGE_09d_DYNAMIC_DONE"
