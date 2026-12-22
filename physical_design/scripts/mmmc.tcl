# sa_top MMMC setup for Innovus Stylus Common UI
#
# MMMC=base  (v1.0, default): 1 RC corner (gsclib045 .tch), 4 views
# MMMC=multi (Phase 2)      : rcworst / rcbest qrcTechFile of gpdk045_v_6_0
#                             + flat +-5 % cell derate, 2 setup + 6 hold views
#   setup : SS (0.90 V, 125 C) + rcworst              -> slowest data path
#   hold  : FF (1.10 V,   0 C) + rcbest               -> fastest data path
#           FF                 + rcworst              -> fast cells, slow clock wires
#           SS                 + rcbest               -> hold in the slow corner
#                                (the slow-SDF GLS corner)
# gsclib045 has only these two PVT points (no typical, no cold-slow lib), so
# temperature inversion cannot be checked.
# View names FUNC_SETUP_VIEW / FUNC_HOLD_VIEW are kept: 07_finish (SDF, power)
# and 08_rail use them.

if {![info exists ::env(PROJ_ROOT)]} {
    error "PROJ_ROOT is not set. Source flow_config.sh before launching Innovus."
}

set root $::env(PROJ_ROOT)
set sdc  $::env(SDC_DIR)
set mmmc_mode $::env(MMMC)

# --------------------------------------------------
# 1. Timing library sets
# --------------------------------------------------
create_library_set -name LIB_SLOW \
    -timing [list $::env(LIB_SLOW)]

create_library_set -name LIB_FAST \
    -timing [list $::env(LIB_FAST)]

# --------------------------------------------------
# 2. Timing conditions: associate each library set
# --------------------------------------------------
create_timing_condition -name TC_SLOW \
    -library_sets [list LIB_SLOW]

create_timing_condition -name TC_FAST \
    -library_sets [list LIB_FAST]

# --------------------------------------------------
# 5. Constraint modes (period-specific SDCs from constraints/gen_sdc.sh)
# --------------------------------------------------
set func_sdc [list [file join $sdc sa_top_func.sdc] [file join $sdc sa_top_func_dft.sdc]]
set scan_sdc [list [file join $sdc sa_top_scan.sdc]]
if {$mmmc_mode eq "multi"} {
    lappend func_sdc [file join $root constraints sa_top_ocv_derate.sdc]
    lappend scan_sdc [file join $root constraints sa_top_ocv_derate.sdc]
}
create_constraint_mode -name FUNC_MODE -sdc_files $func_sdc
create_constraint_mode -name SCAN_MODE -sdc_files $scan_sdc

if {$mmmc_mode eq "base"} {
    # --------------------------------------------------
    # 3. RC corner
    # Initial implementation setup uses the verified QRC .tch
    # --------------------------------------------------
    create_rc_corner -name RC_QRC \
        -qrc_tech $::env(QRC_TCH)

    # --------------------------------------------------
    # 4. Delay corners
    # --------------------------------------------------
    create_delay_corner -name DC_SLOW \
        -timing_condition TC_SLOW \
        -rc_corner RC_QRC

    create_delay_corner -name DC_FAST \
        -timing_condition TC_FAST \
        -rc_corner RC_QRC

    # --------------------------------------------------
    # 6. Analysis views
    # --------------------------------------------------
    create_analysis_view -name FUNC_SETUP_VIEW \
        -constraint_mode FUNC_MODE \
        -delay_corner DC_SLOW

    create_analysis_view -name FUNC_HOLD_VIEW \
        -constraint_mode FUNC_MODE \
        -delay_corner DC_FAST

    create_analysis_view -name SCAN_SETUP_VIEW \
        -constraint_mode SCAN_MODE \
        -delay_corner DC_SLOW

    create_analysis_view -name SCAN_HOLD_VIEW \
        -constraint_mode SCAN_MODE \
        -delay_corner DC_FAST

    # --------------------------------------------------
    # 7. Activate setup and hold views
    # --------------------------------------------------
    set_analysis_view \
        -setup [list FUNC_SETUP_VIEW SCAN_SETUP_VIEW] \
        -hold  [list FUNC_HOLD_VIEW SCAN_HOLD_VIEW]

} else {
    # --------------------------------------------------
    # 3. RC corners: one per (RC extreme, temperature of the lib it is used with)
    # --------------------------------------------------
    create_rc_corner -name RC_WORST_125 -temperature 125 -qrc_tech $::env(QRC_RCWORST)
    create_rc_corner -name RC_BEST_0    -temperature 0   -qrc_tech $::env(QRC_RCBEST)
    create_rc_corner -name RC_WORST_0   -temperature 0   -qrc_tech $::env(QRC_RCWORST)
    create_rc_corner -name RC_BEST_125  -temperature 125 -qrc_tech $::env(QRC_RCBEST)

    # --------------------------------------------------
    # 4. Delay corners
    # --------------------------------------------------
    create_delay_corner -name DC_SS_RCW -timing_condition TC_SLOW -rc_corner RC_WORST_125
    create_delay_corner -name DC_FF_RCB -timing_condition TC_FAST -rc_corner RC_BEST_0
    create_delay_corner -name DC_FF_RCW -timing_condition TC_FAST -rc_corner RC_WORST_0
    create_delay_corner -name DC_SS_RCB -timing_condition TC_SLOW -rc_corner RC_BEST_125

    # --------------------------------------------------
    # 6. Analysis views
    # --------------------------------------------------
    create_analysis_view -name FUNC_SETUP_VIEW       -constraint_mode FUNC_MODE -delay_corner DC_SS_RCW
    create_analysis_view -name SCAN_SETUP_VIEW       -constraint_mode SCAN_MODE -delay_corner DC_SS_RCW
    create_analysis_view -name FUNC_HOLD_VIEW        -constraint_mode FUNC_MODE -delay_corner DC_FF_RCB
    create_analysis_view -name FUNC_HOLD_FF_RCW_VIEW -constraint_mode FUNC_MODE -delay_corner DC_FF_RCW
    create_analysis_view -name FUNC_HOLD_SS_RCB_VIEW -constraint_mode FUNC_MODE -delay_corner DC_SS_RCB
    create_analysis_view -name SCAN_HOLD_VIEW        -constraint_mode SCAN_MODE -delay_corner DC_FF_RCB
    create_analysis_view -name SCAN_HOLD_FF_RCW_VIEW -constraint_mode SCAN_MODE -delay_corner DC_FF_RCW
    create_analysis_view -name SCAN_HOLD_SS_RCB_VIEW -constraint_mode SCAN_MODE -delay_corner DC_SS_RCB

    # --------------------------------------------------
    # 7. Activate setup and hold views
    # --------------------------------------------------
    set_analysis_view \
        -setup [list FUNC_SETUP_VIEW SCAN_SETUP_VIEW] \
        -hold  [list FUNC_HOLD_VIEW FUNC_HOLD_FF_RCW_VIEW FUNC_HOLD_SS_RCB_VIEW \
                     SCAN_HOLD_VIEW SCAN_HOLD_FF_RCW_VIEW SCAN_HOLD_SS_RCB_VIEW]
}
