#=============================================================================
# 08q_quantus.tcl - signoff RC extraction with standalone Quantus (S6a)
# 06/07 extract with the default post_route effort 'medium' (TQuantus, inside
# Innovus). Here effort 'signoff' runs Quantus QRC on the final DB, one SPEF
# per RC corner of mmmc.tcl, for Tempus (08t). Timing is reported again in
# Innovus with the signoff RC to compare with 07 (TQuantus).
# in : results/sa_07_final.enc, qrc_layer.map (LEF layer -> qrcTechFile layer)
# out: results/spef/sa_top_<rc_corner>.spef, results/sa_top_signoff_{slow,fast}.sdf,
#      reports/signoff/08q/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
apply_dont_use
set R [file join $RPT signoff 08q]
file mkdir $R [file join $RES spef]

set_db extract_rc_engine post_route
set_db extract_rc_effort_level signoff
set_db extract_rc_coupled true
set_db extract_rc_lef_tech_file_map [file join $V2 qrc_layer.map]
puts "RC_CORNERS [get_db rc_corners .name]"
extract_rc
foreach c [get_db rc_corners .name] {
    set f [file join $RES spef sa_top_$c.spef]
    write_parasitics -rc_corner $c -spef_file $f
    puts "SPEF $c [file size $f]"
}
# SDF on the signoff RC for the timed GLS (S7): same options as 07_finish.tcl,
# one view per file (slow = FUNC_SETUP_VIEW, fast = FUNC_HOLD_VIEW)
foreach {tag view} {slow FUNC_SETUP_VIEW fast FUNC_HOLD_VIEW} {
    write_sdf [file join $RES sa_top_signoff_${tag}.sdf] -max_view $view -min_view $view -typical_view $view \
        -target_application verilog -interconnect all -recompute_delay_calc
}
time_design -post_route -expanded_views -report_dir [file join $R timing] -report_prefix sa_08q
time_design -post_route -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_08q
puts "STAGE_08q_QUANTUS_DONE"
