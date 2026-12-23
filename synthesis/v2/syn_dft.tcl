#=============================================================================
# syn_dft.tcl - sa_top v2: synthesis + muxed-scan DFT (RTL freeze gates G5, G6)
#
# Env: PROJ_ROOT, LIB_SLOW, SDC (functional SDC, Genus variant), CLK_PERIOD,
#      PCLK_PERIOD; optional PLE=1 (LEF_TECH, LEF_MACRO, QRC_RCWORST):
#      physical layout estimation instead of the zero-wire-load model (S4a)
# DFT decisions (2026-12-23): Genus creates scan_en / scan_in_* / scan_out_*,
# RTL keeps only test_mode; clock gating cells inserted by Genus with their
# test enable on scan_en; 9 chains = 8 in the clk domain + 1 in the PCLK
# domain (no chain crosses domains, so no lockup element is needed).
# Effort: high (D11).
#=============================================================================
set root $::env(PROJ_ROOT)
file mkdir reports outputs
set_db information_level 7

#---------------- libraries ---------------------------------------------------
read_libs $::env(LIB_SLOW)
set bad_cells [get_db lib_cells */OAI32X1]
if {[llength $bad_cells] == 0} { error "OAI32X1 not found in library - check name" }
set_db $bad_cells .dont_use true

# PLE: wire RC from the LEF + QRC tech file (rcworst = setup corner)
if {[info exists ::env(PLE)] && $::env(PLE)} {
    read_physical -lefs [list $::env(LEF_TECH) $::env(LEF_MACRO)]
    set_db qrc_tech_file $::env(QRC_RCWORST)
    puts "PLE_ON qrc=$::env(QRC_RCWORST)"
} else {
    puts "PLE_OFF"
}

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
elaborate sa_top
check_design -all > reports/check_design_elab.rpt

# synchronizers keep their hierarchy (CDC tools, preserve after mapping, L-14)
set sync_hinsts [get_db hinsts -if {.module.name == sa_sync2* || .module.name == sa_rst_sync*}]
puts "SYNC_HINSTS = [llength $sync_hinsts]"
if {[llength $sync_hinsts] == 0} { error "no synchronizer hinsts found" }
set_db $sync_hinsts .ungroup_ok false
set_db [get_db modules -if {.name == sa_sync2* || .name == sa_rst_sync*}] .boundary_opto false

#---------------- constraints -------------------------------------------------
read_sdc $::env(SDC)
if {[info exists ::dc::sdc_failed_commands] && [llength $::dc::sdc_failed_commands] > 0} {
    error "read_sdc failed commands: $::dc::sdc_failed_commands"
}

#---------------- DFT setup (before syn_generic: the ICG test pins) -----------
set_db dft_scan_style muxed_scan
set_db dft_prefix dft_
define_test_signal -name scan_en   -function shift_enable -active high -create_port scan_en
define_test_signal -name test_mode -function test_mode    -active high -lec_value 0 test_mode
# both reset pins are held inactive during test: the cross-reset AND
# (rst_any_n = rst_n & PRESETn, sa_top) is then a controlled internal async
# signal (ASYNC-04 otherwise, first G5 run). -active = the value held in test
# mode, so 1 (= no reset) -> high; "low" gave ASYNC-02 (reset held active).
# -lec_value no_value: LEC keeps the reset logic in the comparison
define_test_signal -name rst_n     -function async_set_reset -active high -lec_value no_value rst_n
define_test_signal -name PRESETn   -function async_set_reset -active high -lec_value no_value PRESETn
define_test_clock  -name tclk  -domain dclk  -period [expr {int($::env(CLK_PERIOD)  * 1000)}] clk
define_test_clock  -name tpclk -domain dpclk -period [expr {int($::env(PCLK_PERIOD) * 1000)}] PCLK

# functional timing: scan_en = 0 (scan shift timing is checked in S4)
set_case_analysis 0 [get_ports scan_en]

set_db lp_insert_clock_gating true
set_db [get_db designs sa_top] .lp_clock_gating_test_signal [get_db test_signals scan_en]
puts "LP_CG_TEST_SIGNAL = [get_db [get_db designs sa_top] .lp_clock_gating_test_signal]"
set_db auto_ungroup none

check_dft_rules > reports/dft_rules_pre_synth.rpt

#---------------- synthesis ---------------------------------------------------
set_db syn_generic_effort high
set_db syn_map_effort     high
set_db syn_opt_effort     high
syn_generic
syn_map
# .base_name: .name is the full path (the S2 trial matched 0 flops, L-23)
set sync_flops [get_db insts -if {.is_flop && (.base_name == sync_ff* || .base_name == rst_ff*)}]
if {[llength $sync_flops] == 0} { error "no synchronizer flops found to preserve" }
puts "SYNC_FLOPS_PRESERVED = [llength $sync_flops]"
set_db $sync_flops .preserve true

check_dft_rules > reports/dft_rules_post_map.rpt

#---------------- scan chains -------------------------------------------------
set NCLK 8
for {set i 0} {$i < $NCLK} {incr i} {
    define_scan_chain -name chain_$i -sdi scan_in_$i -sdo scan_out_$i -create_ports -domain dclk
}
define_scan_chain -name chain_p -sdi scan_in_$NCLK -sdo scan_out_$NCLK -create_ports -domain dpclk
connect_scan_chains

syn_opt

#---------------- reports -----------------------------------------------------
check_dft_rules                 > reports/dft_rules_final.rpt
report_scan_setup               > reports/scan_setup.rpt
report_scan_chains              > reports/scan_chains.rpt
report_clock_gating             > reports/clock_gating.rpt
check_design -all               > reports/check_design_final.rpt
check_timing_intent -verbose    > reports/timing_intent.rpt
report_timing -max_paths 20 -nworst 1 > reports/timing.rpt
report_timing -group clk  -max_paths 5 > reports/timing_clk.rpt
report_timing -group pclk -max_paths 5 > reports/timing_pclk.rpt
report_area                     > reports/area.rpt
report_gates                    > reports/gates.rpt
report_power                    > reports/power.rpt
report_qor                      > reports/qor.rpt

# sanity numbers for the gate decision (printed to the log)
set flops [get_db insts -if {.is_flop}]
puts "G5_FLOPS = [llength $flops]"
puts "G5_LATCHES = [llength [get_db insts -if {.is_latch}]]"
set icgs [get_db insts -if {.base_cell.name == TLATNTSCA*}]
puts "G5_ICG = [llength $icgs]"
set icg_bad 0
foreach g $icgs {
    set te [get_db $g .pins -if {.base_name == SE}]
    set drv [get_db $te .net.drivers.base_name]
    if {$drv ne "scan_en"} { incr icg_bad; if {$icg_bad <= 10} { puts "  ICG_TE [get_db $g .name] <- $drv" } }
}
puts "G5_ICG_TE_NOT_SCAN_EN = $icg_bad"
puts "OAI32X1_INSTANCES = [llength [get_db insts -if {.base_cell.name == OAI32X1}]]"

#---------------- outputs -----------------------------------------------------
write_hdl     > outputs/sa_top_v2_dft.v
write_sdc     > outputs/sa_top_v2_dft.sdc
write_scandef > outputs/sa_top_v2.scandef
write_db -to_file outputs/sa_top_v2_dft.db

# LEC (gate G7): Genus dofiles carry the merged-flop / datapath information
# (GLO-42 sequential merging makes a hand-written name-based LEC fail)
write_do_lec -golden_design rtl    -revised_design outputs/sa_top_v2_dft.v     -logfile lec_rtl_to_final.log > outputs/rtl_to_final.do
write_do_lec -golden_design fv_map -revised_design outputs/sa_top_v2_dft.v     -logfile lec_fv_map_to_final.log > outputs/fv_map_to_final.do

# Modus ATPG hand-off (S4b): creates test_scripts/ (runmodus.atpg.tcl, pin assign)
write_dft_atpg -library $::env(SIM_LIB_FUNC)
puts "SYN_DFT_DONE"
