#=============================================================================
# power_tcf.tcl - S4d: power of the synthesized netlist with the switching
# activity of a gate-level simulation (TCF from Xcelium dumptcf), compared
# with the default vectorless activity of report_power.
#
# Env: DB (Genus DB of the netlist), TCF (activity file), TCF_INST (instance
#      of the design in the TCF, e.g. tb_sa_top.dut), OUT (report prefix)
#=============================================================================
read_db $::env(DB)
report_power > $::env(OUT)_vectorless.rpt
puts "=== help read_tcf"
help read_tcf
read_tcf -tcf_instance $::env(TCF_INST) $::env(TCF)
report_power                 > $::env(OUT)_tcf.rpt
report_power -by_hierarchy -levels 3 > $::env(OUT)_tcf_hier.rpt
puts "POWER_TCF_DONE"
exit
