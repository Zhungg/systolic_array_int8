#=============================================================================
# 01_init.tcl - sa_top v2: import scan netlist, LEF, MMMC (S5a)
# Commands as v1 01_init.tcl, plus import checks written to reports/init/.
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]

set_db init_power_nets  {VDD}
set_db init_ground_nets {VSS}
read_mmmc [file join $V2 scripts mmmc.tcl]
set lefs [list $::env(LEF_TECH) $::env(LEF_MACRO)]
if {$::env(VT) eq "multi"} {
    set gsc [file dirname [file dirname $::env(LEF_MACRO)]]
    foreach v {lvt hvt} { lappend lefs [file join [file dirname $gsc] gsclib045_$v lef gsclib045_${v}_macro.lef] }
}
puts "LEFS: $lefs"
read_physical -lef $lefs
read_netlist $NETLIST -top $DESIGN
init_design

set_db design_process_node 45
apply_dont_use

# global PG connections (v1)
connect_global_net VDD -type pg_pin -pin_base_name VDD -inst_base_name *
connect_global_net VSS -type pg_pin -pin_base_name VSS -inst_base_name *
connect_global_net VDD -type tie_hi
connect_global_net VSS -type tie_lo

#---------------- import checks ----------------------------------------------
set R [file join $RPT init]
file mkdir $R
check_design -type {netlist library timing} -out_file [file join $R check_design.rpt]
check_timing_library_consistency      > [file join $R check_lib_consistency.rpt]
check_timing -verbose                 > [file join $R check_timing.rpt]
report_analysis_coverage              > [file join $R analysis_coverage.rpt]
# timing before placement (no wires): compared with Genus (WNS 0 at 3.4 ns)
time_design -pre_place -path_report -slack_report -num_paths 10 \
    -report_dir [file join $R timing] -report_prefix sa_init
report_timing_summary -checks {setup} -expand_views > [file join $R timing_summary.rpt]
# CDC paths must be bounded by set_max_delay, not timed as synchronous (L-29)
report_timing -from [get_clocks clk]  -to [get_clocks pclk] -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R cdc_clk_to_pclk.rpt]
report_timing -from [get_clocks pclk] -to [get_clocks clk]  -max_paths 3 -view FUNC_SETUP_VIEW > [file join $R cdc_pclk_to_clk.rpt]

puts "INSTANCES = [llength [get_db insts]]"
puts "PORTS     = [llength [get_db ports]]"
puts "NETS      = [llength [get_db nets]]"
puts "VIEWS     = [get_db analysis_views .name]"

write_db $DB(init)
puts "STAGE_01_INIT_DONE"
