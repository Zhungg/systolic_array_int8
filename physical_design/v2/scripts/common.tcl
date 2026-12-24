#=============================================================================
# common.tcl - shared settings for every v2 Innovus stage script (sourced first)
# Based on v1 physical_design/scripts/common.tcl (MMMC=multi branch).
# Environment from physical_design/v2/run_pnr_v2.sh.
#=============================================================================
foreach v {PROJ_ROOT PD_RUN_DIR SYN_RUN_DIR SDC_DIR DESIGN CLK_PERIOD UTIL VT} {
    if {![info exists ::env($v)]} { error "$v is not set. Run through physical_design/v2/run_pnr_v2.sh." }
}
set ROOT   $::env(PROJ_ROOT)
set PD     [file join $ROOT physical_design]
set V2     [file join $PD v2]
set RUN    $::env(PD_RUN_DIR)
set RES    [file join $RUN results]
set RPT    [file join $RUN reports]
set DESIGN $::env(DESIGN)
file mkdir $RES $RPT

# synthesis hand-off (S4a, synthesis/v2/syn_dft.tcl)
set SYN     $::env(SYN_RUN_DIR)
set NETLIST [file join $SYN outputs sa_top_v2_dft.v]
set SCANDEF [file join $SYN outputs sa_top_v2.scandef]
puts "RUN_CONFIG tag=$::env(RUN_TAG) period=$::env(CLK_PERIOD) util=$::env(UTIL) vt=$::env(VT) syn=$SYN"

# 4 of the 12 cores; RAM (9 GB) is the real limit
set_multi_cpu_usage -local_cpu 4

set DB(init)  [file join $RES sa_01_init.enc]
set DB(fp)    [file join $RES sa_02_floorplan.enc]
set DB(pwr)   [file join $RES sa_03_power.enc]
set DB(place) [file join $RES sa_04_place.enc]
set DB(cts)   [file join $RES sa_05_cts.enc]
set DB(route) [file join $RES sa_06_route.enc]
set DB(final) [file join $RES sa_07_final.enc]

# re-applied after every read_db (attribute is not always saved)
proc apply_dont_use {} {
    # OAI32X1 (Assura DRC issue, v1) and, with VT=multi, its LVT/HVT twins
    foreach c [get_db base_cells -if {.name == OAI32X1 || .name == OAI32X1LVT || .name == OAI32X1HVT}] {
        set_db $c .dont_use true
        puts "DONT_USE [get_db $c .name] = [get_db $c .dont_use]"
    }
    apply_timing_mode
}

# OCV + CPPR from the start, flat +-5 % cell derate on every delay corner
# (gsclib045 has no AOCV/LVF). Not in the SDC: Innovus 23.1 ignores
# set_timing_derate in constraint-mode files (TCLCMD-1015, v1 L-08).
proc apply_timing_mode {} {
    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    set dcs [get_db delay_corners .name]
    set_timing_derate -delay_corner $dcs -early 0.95 -cell_delay
    set_timing_derate -delay_corner $dcs -late  1.05 -cell_delay
    puts "TIMING_MODE ocv + cppr both, cell derate early 0.95 / late 1.05 on: $dcs"
}
