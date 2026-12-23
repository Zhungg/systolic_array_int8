#=============================================================================
# sa_top_cdc.sdc - clock intent for Conformal CDC only (gate G4)
#
# Not the implementation SDC: synthesis / STA time the crossings with
# set_max_delay (docs/SPEC_v2.md section 7). For CDC the two clocks are
# declared asynchronous so the tool checks every crossing structurally.
#=============================================================================
create_clock -name clk  -period 2.4  [get_ports clk]
create_clock -name pclk -period 10.0 [get_ports PCLK]
set_clock_groups -asynchronous -group {clk} -group {pclk}

set_case_analysis 0 [get_ports test_mode]

set_input_delay  0.5 -clock clk  [get_ports {a_valid a_data* a_bank w_valid w_data* w_bank c_ready}]
set_output_delay 0.5 -clock clk  [get_ports {a_ready w_ready c_valid c_data*}]
set_input_delay  2.0 -clock pclk [get_ports {PSEL PENABLE PWRITE PADDR* PWDATA*}]
set_output_delay 2.0 -clock pclk [get_ports {PRDATA* PREADY PSLVERR irq}]
