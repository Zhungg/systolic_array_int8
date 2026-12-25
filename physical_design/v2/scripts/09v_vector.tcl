#=============================================================================
# 09v_vector.tcl - Voltus vector-based dynamic power + rail on the timed GLS VCD (S7e)
#   VCD : t_power (dense streaming, 16 tiles x 64 rows), routed netlist + signoff
#         slow SDF, clk 3.4 ns (tb/v2/run_gls.sh PD_TAG=.. SDF_CORNER=slow VCD=1)
#   1. vector profile over the whole VCD (power per time window) -> worst window
#   2. VCD_WINDOW="<start_ns> <end_ns>" set: dynamic_vectorbased power on that
#      window + dynamic rail (as 09d). Without VCD_WINDOW the stage stops after 1.
# in : results/sa_07_final.enc, results/spef (08q), voltus/pgv (09p), VCD
# out: voltus/vector_profile, voltus/vector_power, voltus/vector_rail,
#      reports/voltus/vector/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts voltus_common.tcl]
set R [file join $RPT voltus vector]
file mkdir $R
set vcd [expr {[info exists ::env(VCD_FILE)] ? $::env(VCD_FILE) : [file join $ROOT tb v2 work_gls $::env(RUN_TAG)_sdf_slow_t$::env(CLK_PERIOD) t_power_s1.vcd]}]
if {![file exists $vcd]} { error "VCD $vcd not found: run the timed GLS with VCD=1 first" }
puts "VCD_FILE = $vcd"
load_design
write_pads [file join $VD pads]
set_db power_view $VIEW

if {![info exists ::env(VCD_WINDOW)]} {
    #---------------- 1. vector profile -----------------------------------------------
    set_db power_method vector_profile
    set_db power_output_dir [file join $VD vector_profile]
    read_activity_file -reset
    read_activity_file -format VCD -scope tb_sa_top.dut $vcd
    # vector / dynamic power: -out_file is taken relative to power_output_dir
    # (first run: the absolute path was appended to it); copy to $R afterwards
    report_power -time_based_report -out_file profile.rpt
    file copy -force [file join $VD vector_profile profile.rpt] $R
    puts "STAGE_09v_VECTOR_DONE (profile only: set VCD_WINDOW from [file join $R profile.rpt])"
    return
}

#---------------- 2. vector-based power on the window + dynamic rail -----------------
lassign $::env(VCD_WINDOW) t0 t1
puts "VCD_WINDOW = $t0 .. $t1 ns"
set_db power_method dynamic_vectorbased
set_db power_output_dir [file join $VD vector_power]
read_activity_file -reset
read_activity_file -format VCD -scope tb_sa_top.dut -start ${t0}ns -end ${t1}ns $vcd
# 20 ps: a 5-cycle window (17 ns) at 10 ps is 1700 rail steps, over the
# limit of 1000 (VOLTUS_RAIL-5073 in the first vector-based run)
set_dynamic_power_simulation -resolution 20ps
report_power -out_file power.rpt                    ;# relative to power_output_dir (see above)
file copy -force [file join $VD vector_power power.rpt] $R

set_rail_analysis_config -method dynamic -accuracy hd -analysis_view $VIEW \
    -power_grid_libraries [pgv_libs] -extraction_tech_file $::env(QRC_RCWORST) \
    -temperature $TEMP -voltage_source_search_distance 50
set_dynamic_rail_simulation -resolution 20
# current files: power_output_dir for dynamic power (rail_common looks in both)
rail_common [file join $VD pads] [list [file join $VD vector_power] $R] dynamic
report_rail -type domain -output_dir [file join $VD vector_rail] ALL
puts "STAGE_09v_VECTOR_DONE"
