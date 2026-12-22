#=============================================================================
# syn_trial.tcl - S2 synthesis trial of sa_top v2 (no DFT, SVT only)
#
# Purpose: compare MAC_ARCH 0 / 1 / 2 (spec section 5, decision D3) on slack,
# area and power at one clock period before the full S4 flow.
# Env: PROJ_ROOT, LIB_SLOW, MAC_ARCH, SDC (path of the generated SDC)
# Effort: high for generic / map / opt (decision D11).
#=============================================================================
set root     $::env(PROJ_ROOT)
set mac_arch $::env(MAC_ARCH)

file mkdir reports outputs
set_db information_level 7

#---------------- libraries ---------------------------------------------------
read_libs $::env(LIB_SLOW)
set bad_cells [get_db lib_cells */OAI32X1]
if {[llength $bad_cells] == 0} { error "OAI32X1 not found in library - check name" }
set_db $bad_cells .dont_use true

#---------------- RTL ---------------------------------------------------------
set files {}
set fh [open $root/rtl/filelist_v2.f r]
foreach line [split [read $fh] "\n"] {
    set line [string trim $line]
    if {$line ne "" && ![string match "#*" $line]} { lappend files $root/$line }
}
close $fh
set_db hdl_error_on_blackbox true
read_hdl -sv $files
elaborate sa_top -parameters [list [list MAC_ARCH $mac_arch]]
check_design -all > reports/check_design_elab.rpt

# CDC synchronizers / reset synchronizers must survive synthesis untouched.
# .preserve is refused on unmapped flops (TUI-210) and on partially mapped
# hinsts (TUI-214), so: before mapping keep the hierarchy (no ungroup, no
# boundary optimization - the module boundary stays visible for CDC tools),
# after syn_map preserve the mapped synchronizer flops.
set sync_hinsts [get_db hinsts -if {.module.name == sa_sync2* || .module.name == sa_rst_sync*}]
puts "SYNC_HINSTS = [llength $sync_hinsts]"
if {[llength $sync_hinsts] == 0} { error "no synchronizer hinsts found" }
set_db $sync_hinsts .ungroup_ok false
set_db [get_db modules -if {.name == sa_sync2* || .name == sa_rst_sync*}] .boundary_opto false

#---------------- constraints -------------------------------------------------
read_sdc $::env(SDC)
# a silently dropped constraint would make every number below meaningless
if {[info exists ::dc::sdc_failed_commands] && [llength $::dc::sdc_failed_commands] > 0} {
    error "read_sdc failed commands: $::dc::sdc_failed_commands"
}
check_timing_intent -verbose > reports/timing_intent.rpt

#---------------- clock gating ------------------------------------------------
set_db lp_insert_clock_gating true

# keep the hierarchy so report_area gives a per-block breakdown
set_db auto_ungroup none

#---------------- synthesis ---------------------------------------------------
set_db syn_generic_effort high
set_db syn_map_effort     high
set_db syn_opt_effort     high

syn_generic
syn_map
set sync_flops [get_db insts -if {.name == sync_ff* || .name == rst_ff*}]
puts "SYNC_FLOPS_PRESERVED = [llength $sync_flops]"
set_db $sync_flops .preserve true
syn_opt

#---------------- reports -----------------------------------------------------
report_timing -max_paths 20 -nworst 1          > reports/timing.rpt
report_timing -group clk  -max_paths 5         > reports/timing_clk.rpt
report_timing -group pclk -max_paths 5         > reports/timing_pclk.rpt
# paths that end inside the systolic array (PE MAC) - the part MAC_ARCH changes
if {[catch {
    set pe_d [get_db [get_db insts -if {.name == *u_array*reg*}] .pins -if {.base_name == D}]
    puts "PE_ENDPOINT_PINS = [llength $pe_d]"
    report_timing -max_paths 5 -to $pe_d > reports/timing_pe.rpt
} msg]} { puts "timing_pe report failed: $msg" }
report_area                                    > reports/area.rpt
report_gates                                   > reports/gates.rpt
report_clock_gating                            > reports/clock_gating.rpt
report_power                                   > reports/power.rpt
report_qor                                     > reports/qor.rpt
check_design -all                              > reports/check_design_final.rpt

if {[catch {puts "TRIAL_SUMMARY arch=$mac_arch period=$::env(CLK_PERIOD) slack=[get_db current_design .slack]"} msg]} {
    puts "TRIAL_SUMMARY slack attribute not available: $msg"
}
write_hdl > outputs/sa_top_v2_syn.v
puts "SYN_TRIAL_DONE"
