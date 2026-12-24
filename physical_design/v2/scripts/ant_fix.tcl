#=============================================================================
# ant_fix.tcl - antenna ECO for routed sa_top v2 (L-37), sourced by
# 06_route.tcl after the post-route optimisation (or by a probe on a DB).
#   1. delete + route_eco the nets in the antenna report (layer jumping)
#   2. pins still violating: one LVT clock buffer per pin, next to the sink,
#      so the long Metal7 wire no longer ends on the 0.0162 um2 CK gate
#      (PAR rule on Metal7 has no diffusion term: diodes do not help)
#   3. route_eco, opt_design -post_route -drv and -hold, route_eco -fix_drc
# needs: $R (report dir), proc names below are local to this file
#=============================================================================
proc af_nets {f} {
    set fh [open $f r]; set nets {}
    while {[gets $fh l] >= 0} { if {[regexp {^Net (\S+)} $l -> n]} { lappend nets $n } }
    close $fh; return [lsort -unique $nets]
}
proc af_pins {f} {
    set fh [open $f r]; set pins {}
    while {[gets $fh l] >= 0} { if {[regexp {^\s+PIN: (\S+) \(\S+\) (\S+)} $l -> i t]} { lappend pins $i/$t } }
    close $fh; return [lsort -unique $pins]
}
proc af_count {f} {
    set fh [open $f r]; set t [read $fh]; close $fh
    set n 0; regexp {Total number of process antenna violations:\s*(\d+)} $t -> n; return $n
}
set AD [file join $R antenna_eco]
file mkdir $AD
check_antenna -out_file [file join $AD antenna_0.rpt]
puts "ANT_ECO_0 = [af_count [file join $AD antenna_0.rpt]]"
if {[af_count [file join $AD antenna_0.rpt]] > 0} {
    set nets [af_nets [file join $AD antenna_0.rpt]]
    puts "ANT_ECO_REROUTE nets: $nets"
    delete_routes -net $nets
    route_eco
    check_antenna -out_file [file join $AD antenna_1.rpt]
    puts "ANT_ECO_1 = [af_count [file join $AD antenna_1.rpt]]"
    set pins [af_pins [file join $AD antenna_1.rpt]]
    set vt [expr {$::env(VT) eq "multi" ? "LVT" : ""}]
    set k 0
    foreach p $pins {
        incr k
        # at the sink pin (-relative_distance_to_sink is one-sink nets only,
        # IMPOPT-3135); the tool legalises the location
        set loc [lrange [join [get_db pin:$p .location]] 0 1]
        puts "ANT_ECO_BUFFER $p at $loc"
        # plain string: [list $p] braces names with [..] (IMPOPT-168)
        eco_add_repeater -pins $p -cells CLKBUFX4$vt -location $loc -name ANT_ECO_BUF_$k
    }
    if {$pins ne {}} { route_eco }
    check_antenna -out_file [file join $AD antenna_2.rpt]
    puts "ANT_ECO_2 = [af_count [file join $AD antenna_2.rpt]]"
}
opt_design -post_route -drv -report_dir [file join $AD opt_drv] -report_prefix sa_drv
# the ECO buffers change clock latency: probe showed hold +0.028 -> +0.004 ns
opt_design -post_route -hold -report_dir [file join $AD opt_hold] -report_prefix sa_hold
route_eco -fix_drc
