#=============================================================================
# 09s_static.tcl - Voltus static power + static rail (IR, power-grid EM, Reff) (S7b)
#   power : power_method static, default activity (input 0.2, period = clk)
#   rail  : static hd with the 09p PGVs, rcworst, 125 C, average EM from the
#           PDK ICT em_model (gpdk045 ict/GPDK045_rcworst.ict), Reff
# in : results/sa_07_final.enc, results/spef (08q), voltus/pgv (09p)
# out: voltus/static_power, voltus/static_rail, voltus/reff, reports/voltus/static/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts voltus_common.tcl]
set R [file join $RPT voltus static]
file mkdir $R
load_design
write_pads [file join $VD pads]

#---------------- static power ------------------------------------------------------
set_db power_method static
set_db power_view $VIEW
set_db power_write_static_currents true
set_db power_output_dir [file join $VD static_power]
set_default_switching_activity -input_activity 0.2 -period $::env(CLK_PERIOD)
propagate_activity
report_power -out_file [file join $R power.rpt]
report_power -clock_network all -out_file [file join $R power_clock.rpt]

#---------------- static rail ---------------------------------------------------------
set_rail_analysis_config -method static -accuracy hd -analysis_view $VIEW \
    -power_grid_libraries [pgv_libs] -extraction_tech_file $::env(QRC_RCWORST) \
    -temperature $TEMP -voltage_source_search_distance 50 \
    -ict_em_models [em_ict_file [file join $::env(GPDK) ict GPDK045_rcworst.ict] [file join $VD GPDK045_rcworst_em.ict]] -avg_em_analysis true \
    -enable_rlrp_analysis true
# current files: next to the report_power -out_file ($R) for static power,
# not power_output_dir (first 09s run: VOLTUS-1322 missing static_VDD.ptiavg)
rail_common [file join $VD pads] [list $R [file join $VD static_power]] static
report_rail -type domain -output_dir [file join $VD static_rail] ALL

#---------------- effective resistance ---------------------------------------------------
report_resistance -domain_name ALL -output_dir [file join $VD reff]
puts "STAGE_09s_STATIC_DONE"
