#=============================================================================
# cts_power.tcl - vectorless power of a post-CTS DB (CTS A/B comparison, S5e)
#   env CTS_CFG -> reads results/sa_05_cts_<CFG>.enc, writes reports/cts_<CFG>/power*.rpt
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set CFG $::env(CTS_CFG)
read_db [file join $RES sa_05_cts_$CFG.enc]
set R [file join $RPT cts_$CFG]
report_power -out_file [file join $R power.rpt]
report_power -clock_network all -out_file [file join $R power_clock.rpt]
puts "CTS_POWER_DONE"
