#=============================================================================
# 08t_tempus.tcl - signoff STA in Tempus with SI on the Quantus SPEFs (S6b)
# Same MMMC as Innovus (viewDefinition.tcl of the final DB: mmmc.tcl views,
# Innovus mode SDCs, CCOpt latency files; 2 setup + 6 hold views, 4 RC corners).
# As in the
# Innovus stages, OCV + CPPR + flat +-5 % cell derate (apply_timing_mode).
# in : results/sa_top_postroute.v (07), results/spef/sa_top_<rc_corner>.spef (08q)
# out: reports/signoff/08t/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set R [file join $RPT signoff 08t]
file mkdir $R

# MMMC as Innovus left it in the final DB: mmmc.tcl views + the per-view
# latency.sdc written by CCOpt (I/O latency update: set_clock_latency -source
# < 0 on clk / PCLK). With mmmc.tcl alone the IO paths see an ideal launch
# clock against a propagated capture clock (first run: hold in2reg -0.122 ns
# in FUNC_HOLD_SS_RCB_VIEW, reports/signoff/08t_sdc).
read_mmmc [file join $DB(final) viewDefinition.tcl]
read_netlist [file join $RES sa_top_postroute.v] -top $DESIGN
init_design
apply_timing_mode
# the SDCs are pre-CTS (ideal clocks); Innovus propagates them after CTS, Tempus
# does not: without this the first run reported Net Latency 0.000 (I)
# SDC at the prompt needs the modes set interactive (TCLCMD-1048)
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
foreach c [get_db rc_corners .name] {
    read_spef -rc_corner $c [file join $RES spef sa_top_$c.spef]
}
report_annotated_parasitics > [file join $R annotated_parasitics.rpt]
# crosstalk delta delay on every view
set_db delaycal_enable_si true
puts "VIEWS setup=[get_db [get_db analysis_views -if {.is_setup}] .name] hold=[get_db [get_db analysis_views -if {.is_hold}] .name]"

report_analysis_coverage > [file join $R analysis_coverage.rpt]
check_timing -verbose > [file join $R check_timing.rpt]
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary -checks {setup hold drv clock} -expand_views > [file join $R timing_summary.rpt]
foreach v [get_db [get_db analysis_views -if {.is_setup}] .name] {
    report_timing -late -max_paths 20 -view $v > [file join $R setup_$v.rpt]
}
foreach v [get_db [get_db analysis_views -if {.is_hold}] .name] {
    report_timing -early -max_paths 20 -view $v > [file join $R hold_$v.rpt]
}
report_timing -check_type recovery -max_paths 3 > [file join $R recovery.rpt]
report_timing -check_type removal  -max_paths 3 > [file join $R removal.rpt]
report_constraint -all_violators > [file join $R all_violators.rpt]
# glitch: update_glitch before the noise report
update_glitch
report_noise -failure -out_file [file join $R noise.rpt]   ;# one file per view: noise.rpt_<view>
# PBA on the worst GBA paths (GBA takes the worst slew, PBA retimes per path)
# per view (without -view the first run listed output-delay paths only)
foreach v [get_db [get_db analysis_views -if {.is_setup}] .name] {
    report_timing -late -retime path_slew_propagation -max_paths 50 -nworst 1 -max_slack 0.05 -view $v > [file join $R setup_pba_$v.rpt]
}
foreach v [get_db [get_db analysis_views -if {.is_hold}] .name] {
    report_timing -early -retime path_slew_propagation -max_paths 50 -nworst 1 -max_slack 0.05 -view $v > [file join $R hold_pba_$v.rpt]
}
report_analysis_summary > [file join $R analysis_summary.rpt]
puts "STAGE_08t_TEMPUS_DONE"
