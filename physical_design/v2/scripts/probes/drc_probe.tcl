# drc_probe.tcl - check_drc on one DB (env PROBE_DB), for locating L-35
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db [file join $RES $::env(PROBE_DB)]
set f [file join $RPT route drc_probe_[file rootname $::env(PROBE_DB)].rpt]
file mkdir [file dirname $f]
check_drc -limit 100000 -out_file $f
puts "PROBE_DONE $f"
