#=============================================================================
# 05_cts.tcl - sa_top v2 clock tree + post-CTS optimisation (S5e)
#
# Plan agreed 2026-12-24 (skills cts + innovus-block ch11):
#   CTS_CFG=A : CCOpt default topology (clustering, useful skew)
#   CTS_CFG=B : flexible H-tree (4 x 4 taps) on the top of the clk tree,
#               CCOpt below it (hybrid)
#   both      : design_flow_effort extreme + opt_skew_ccopt extreme (D11,
#               from CTS on), LVT clock cells (VT=multi), NDR 2W2S trunk on
#               Metal4/Metal5, leaf on Metal3/Metal4 (L-38), max transition 0.15 ns,
#               skew target auto, then opt_design -post_cts -hold
# Output: results/sa_05_cts_<CFG>.enc, reports/cts_<CFG>/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set CFG [expr {[info exists ::env(CTS_CFG)] ? $::env(CTS_CFG) : "A"}]
if {$CFG ni {A B}} { error "CTS_CFG must be A or B, not $CFG" }
read_db $DB(place)
apply_dont_use
set R [file join $RPT cts_$CFG]
file mkdir $R
puts "CTS_CFG = $CFG"

#---------------- flow effort (D11) -------------------------------------------
set_db design_flow_effort extreme
set_db opt_skew_ccopt extreme

#---------------- route rules / route types -----------------------------------
# L-38: the gpdk045 deck rule VIAk.X.3_VIAk.X.4 needs >= 2 vias common to all
# levels of a Metal1..Metal6 (Metal2..Metal7, Metal3..Metal8) stack. With the
# clock on Metal5..Metal8 the Metal1 pins were reached by straight stacks:
# 447 PVS errors with single cuts, still 287 with min_cut 2 because the
# router alternates 2x1/1x2 cuts (and E/W/N/S offsets) per level, which share
# one cut column only. Clock now on Metal3..Metal5 (no 6-metal stack), user
# decision 2026-12-24; min_cut 2 kept.
create_route_rule -name CTS_2W2S -width_multiplier {Metal4:Metal5 2} -spacing_multiplier {Metal4:Metal5 2} \
    -min_cut {Via1:Via4 2}
create_route_rule -name CTS_LEAF_2CUT -min_cut {Via1:Via3 2}
create_route_type -name cts_trunk -route_rule CTS_2W2S -prefer_multi_cut_via \
    -top_preferred_layer Metal5 -bottom_preferred_layer Metal4 -preferred_routing_layer_effort high
create_route_type -name cts_leaf -route_rule CTS_LEAF_2CUT -prefer_multi_cut_via \
    -top_preferred_layer Metal4 -bottom_preferred_layer Metal3 -preferred_routing_layer_effort high
# CCOpt predicts the via type of NanoRoute from this setting (cts RAK ch01)
set_db route_detail_use_multi_cut_via_effort high
set_db cts_route_type_trunk cts_trunk
set_db cts_route_type_top   cts_trunk
set_db cts_route_type_leaf  cts_leaf

#---------------- cells, targets ----------------------------------------------
set vt [expr {$::env(VT) eq "multi" ? "LVT" : ""}]
set bufs {} ; set invs {} ; set icgs {}
foreach s {2 3 4 6 8 12 16 20} { lappend bufs CLKBUFX${s}$vt }
foreach s {1 2 3 4 6 8 12 16 20} { lappend invs CLKINVX${s}$vt }
foreach s {2 3 4 6 8 12 16 20} { lappend icgs TLATNTSCAX${s}$vt }
set bufs [get_db [get_db base_cells $bufs] .name]
set invs [get_db [get_db base_cells $invs] .name]
set icgs [get_db [get_db base_cells $icgs] .name]
puts "CTS_BUFFERS = $bufs"
puts "CTS_INVERTERS = $invs"
puts "CTS_CLOCK_GATES = $icgs"
set_db cts_buffer_cells       $bufs
set_db cts_inverter_cells     $invs
set_db cts_clock_gating_cells $icgs
set_db cts_target_max_transition_time 0.15

#---------------- spec + checks -----------------------------------------------
check_design -type cts -out_file [file join $R check_design_cts.rpt]
create_clock_tree_spec -out_file [file join $R clock_tree.spec]
# -out_file only writes the spec; source it so the clock trees exist in the
# DB (IMPCCOPT-2004 "no clock trees are defined" in create_flexible_htree, L-34)
source [file join $R clock_tree.spec]
foreach sg [get_db skew_groups] { puts "SKEW_GROUP [get_db $sg .name]" }
foreach ct [get_db clock_trees] { puts "CLOCK_TREE [get_db $ct .name]" }

#---------------- B: flexible H-tree on the clk tree --------------------------
if {$CFG eq "B"} {
    set cb [lrange [join [get_db current_design .core_bbox]] 0 3]
    puts "HTREE sink_grid_box $cb"
    create_flexible_htree -name htree_clk -source [get_db ports clk] \
        -sink_grid {4 4} -sink_grid_box $cb -sink_grid_sink_area {40 40} \
        -sink_instance_prefix HTREE_TAP \
        -trunk_cell CLKBUFX20$vt -final_cell CLKBUFX16$vt \
        -image_directory [file join $R htree_pics]
    synthesize_flexible_htrees
}

#---------------- CTS + post-CTS opt ------------------------------------------
clock_opt_design -check_cts_config
clock_opt_design -report_dir [file join $R clock_opt] -report_prefix sa_cts
opt_design -post_cts -hold -report_dir [file join $R opt_hold] -report_prefix sa_cts_hold
puts "CTS_INSTS = [llength [get_db insts]]"
write_db [file join $RES sa_05_cts_$CFG.enc]   ;# before the reports (L-33)

#---------------- reports -----------------------------------------------------
report_clock_trees -summary -out_file [file join $R clock_trees_summary.rpt]
report_clock_trees          -out_file [file join $R clock_trees.rpt]
report_skew_groups          -out_file [file join $R skew_groups.rpt]
check_place [file join $R check_place.rpt]
# threshold-voltage mix of the standard cells
set nl 0 ; set nh 0 ; set ns 0
foreach n [get_db insts .base_cell.name] {
    if {[string match *LVT $n]} { incr nl } elseif {[string match *HVT $n]} { incr nh } else { incr ns }
}
puts "VT_MIX svt=$ns lvt=$nl hvt=$nh"
time_design -post_cts -expanded_views -path_report -slack_report -drv_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_cts
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
report_timing -check_type recovery -max_paths 3 > [file join $R recovery.rpt]
time_design -post_cts -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_cts
# removal is not reported after time_design -hold either (TCLCMD-1045, L-34):
# switch to simultaneous setup/hold mode, reporting only, at the very end
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing -check_type removal -max_paths 3 > [file join $R removal.rpt]
puts "STAGE_05_CTS_DONE"
