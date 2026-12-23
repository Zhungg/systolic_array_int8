#=============================================================================
# atpg_v2.tcl - Modus 20.1 ATPG for sa_top v2 (S4b): scan chain test,
# stuck-at (static) and transition (dynamic, launch-off-capture) patterns
#
# run with: RUN_TAG=<tag> MODUS_TCL=$PROJ_ROOT/synthesis/v2/atpg_v2.tcl \
#           bash synthesis/v2/run_atpg_v2.sh      (cwd = synthesis/v2_runs/<tag>)
# input : test_scripts/sa_top.test_netlist.v, test_scripts/sa_top.FULLSCAN.pinassign
#         (Genus write_dft_atpg). Pin assign: test_mode +TI, rst_n/PRESETn +SC,
#         scan_en +SE, clk/PCLK -ES, scan_in_0..8 / scan_out_0..8.
# Based on the Genus template test_scripts/runmodus.atpg.tcl, changes:
#   * -allowmissingmodules no (template: yes) - every cell must have a model
#   * build_faultmodel -includedynamic yes: static + transition faults
#   * create_scanchain_tests first, then stuck-at, then transition; every
#     experiment is written (write_vectors) and committed, so the coverage of
#     each step is credited to the next one
#   * report_fault_statistics after each commit (numbers for the log)
#=============================================================================
set_db workdir ./test_scripts
set WORKDIR [get_db workdir]
set_option stdout summary
set ::env(CDS_LIC_REPORT) yes
set_db stop_on_severity error

file delete -force $WORKDIR/tbdata
file delete -force $WORKDIR/testresults

#---------------- logic model -------------------------------------------------
build_model \
    -cell                sa_top \
    -techlib             $::env(SIM_LIB_FUNC) \
    -designsource        $WORKDIR/sa_top.test_netlist.v \
    -allowmissingmodules no \
    -messagecounteach    100

#---------------- test mode ---------------------------------------------------
build_testmode \
    -testmode   FULLSCAN \
    -assignfile $WORKDIR/sa_top.FULLSCAN.pinassign \
    -modedef    FULLSCAN

report_test_structures \
    -testmode        FULLSCAN \
    -reportscanchain all

verify_test_structures \
    -messagecount TSV-016=10,TSV-024=10,TSV-315=10,TSV-027=10 \
    -testmode     FULLSCAN

#---------------- fault model: static + dynamic (transition) ------------------
build_faultmodel \
    -includedynamic yes

#---------------- 1. scan chain integrity test --------------------------------
create_scanchain_tests \
    -experiment sa_chain \
    -testmode   FULLSCAN
write_vectors \
    -inexperiment sa_chain \
    -testmode     FULLSCAN \
    -language     verilog \
    -scanformat   parallel
commit_tests \
    -inexperiment sa_chain \
    -testmode     FULLSCAN

#---------------- 2. stuck-at -------------------------------------------------
create_logic_tests \
    -experiment sa_static \
    -testmode   FULLSCAN
write_toggle_gram \
    -experiment sa_static \
    -testmode   FULLSCAN
write_vectors \
    -inexperiment sa_static \
    -testmode     FULLSCAN \
    -language     verilog \
    -scanformat   parallel
commit_tests \
    -inexperiment sa_static \
    -testmode     FULLSCAN
report_fault_statistics \
    -testmode FULLSCAN

#---------------- 3. transition (delay) ---------------------------------------
create_logic_delay_tests \
    -experiment sa_dynamic \
    -testmode   FULLSCAN
write_vectors \
    -inexperiment sa_dynamic \
    -testmode     FULLSCAN \
    -language     verilog \
    -scanformat   parallel
commit_tests \
    -inexperiment sa_dynamic \
    -testmode     FULLSCAN
report_fault_statistics \
    -testmode FULLSCAN

puts "ATPG_V2_DONE"
exit
