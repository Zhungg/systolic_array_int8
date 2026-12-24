# sa_top v2 MMMC setup for Innovus Stylus Common UI
# Same corners as v1 MMMC=multi (physical_design/scripts/mmmc.tcl):
#   setup : SS (0.90 V, 125 C) + rcworst              -> slowest data path
#   hold  : FF (1.10 V,   0 C) + rcbest               -> fastest data path
#           FF                 + rcworst              -> fast cells, slow clock wires
#           SS                 + rcbest               -> hold in the slow corner
# gsclib045 has only these two PVT points (no typical, no cold-slow lib).
# Constraint modes (constraints/v2/gen_sdc_v2.sh, Innovus variant):
#   FUNC_MODE : sa_top_v2_func.sdc (clk + PCLK async, CDC -datapath_only)
#               + sa_top_v2_func_dft.sdc (scan_en = 0, scan ports false)
#   SCAN_MODE : sa_top_v2_scan.sdc (shift, scan_en = 1, test_mode = 1)
if {![info exists ::env(SDC_DIR)]} {
    error "SDC_DIR is not set. Run through physical_design/v2/run_pnr_v2.sh."
}
set sdc $::env(SDC_DIR)

# VT=multi (D10): SVT + LVT + HVT at the same PVT points. Cell names differ
# (CLKBUFX8 / CLKBUFX8LVT / CLKBUFX8HVT).
set libs_slow [list $::env(LIB_SLOW)]
set libs_fast [list $::env(LIB_FAST)]
if {[info exists ::env(VT)] && $::env(VT) eq "multi"} {
    # renamed copies (library slow_vdd1v0_lvt, ...) from make_mvt_libs.sh:
    # the PDK files all say library(slow_vdd1v0) and the SDC driving cell
    # BUFX2 is lost after read_db (IMPCTE-285, L-36)
    set mvt [file join $::env(PROJ_ROOT) physical_design v2_libs]
    foreach v {lvt hvt} {
        lappend libs_slow [file join $mvt slow_vdd1v0_basicCells_$v.lib]
        lappend libs_fast [file join $mvt fast_vdd1v0_basicCells_$v.lib]
    }
}
puts "MMMC_LIBS slow: $libs_slow"
puts "MMMC_LIBS fast: $libs_fast"
create_library_set -name LIB_SLOW -timing $libs_slow
create_library_set -name LIB_FAST -timing $libs_fast

create_timing_condition -name TC_SLOW -library_sets [list LIB_SLOW]
create_timing_condition -name TC_FAST -library_sets [list LIB_FAST]

create_constraint_mode -name FUNC_MODE -sdc_files [list [file join $sdc sa_top_v2_func.sdc] [file join $sdc sa_top_v2_func_dft.sdc]]
create_constraint_mode -name SCAN_MODE -sdc_files [list [file join $sdc sa_top_v2_scan.sdc]]

# one RC corner per (RC extreme, temperature of the lib it is used with)
create_rc_corner -name RC_WORST_125 -temperature 125 -qrc_tech $::env(QRC_RCWORST)
create_rc_corner -name RC_BEST_0    -temperature 0   -qrc_tech $::env(QRC_RCBEST)
create_rc_corner -name RC_WORST_0   -temperature 0   -qrc_tech $::env(QRC_RCWORST)
create_rc_corner -name RC_BEST_125  -temperature 125 -qrc_tech $::env(QRC_RCBEST)

create_delay_corner -name DC_SS_RCW -timing_condition TC_SLOW -rc_corner RC_WORST_125
create_delay_corner -name DC_FF_RCB -timing_condition TC_FAST -rc_corner RC_BEST_0
create_delay_corner -name DC_FF_RCW -timing_condition TC_FAST -rc_corner RC_WORST_0
create_delay_corner -name DC_SS_RCB -timing_condition TC_SLOW -rc_corner RC_BEST_125

create_analysis_view -name FUNC_SETUP_VIEW       -constraint_mode FUNC_MODE -delay_corner DC_SS_RCW
create_analysis_view -name SCAN_SETUP_VIEW       -constraint_mode SCAN_MODE -delay_corner DC_SS_RCW
create_analysis_view -name FUNC_HOLD_VIEW        -constraint_mode FUNC_MODE -delay_corner DC_FF_RCB
create_analysis_view -name FUNC_HOLD_FF_RCW_VIEW -constraint_mode FUNC_MODE -delay_corner DC_FF_RCW
create_analysis_view -name FUNC_HOLD_SS_RCB_VIEW -constraint_mode FUNC_MODE -delay_corner DC_SS_RCB
create_analysis_view -name SCAN_HOLD_VIEW        -constraint_mode SCAN_MODE -delay_corner DC_FF_RCB
create_analysis_view -name SCAN_HOLD_FF_RCW_VIEW -constraint_mode SCAN_MODE -delay_corner DC_FF_RCW
create_analysis_view -name SCAN_HOLD_SS_RCB_VIEW -constraint_mode SCAN_MODE -delay_corner DC_SS_RCB

set_analysis_view \
    -setup [list FUNC_SETUP_VIEW SCAN_SETUP_VIEW] \
    -hold  [list FUNC_HOLD_VIEW FUNC_HOLD_FF_RCW_VIEW FUNC_HOLD_SS_RCB_VIEW \
                 SCAN_HOLD_VIEW SCAN_HOLD_FF_RCW_VIEW SCAN_HOLD_SS_RCB_VIEW]
