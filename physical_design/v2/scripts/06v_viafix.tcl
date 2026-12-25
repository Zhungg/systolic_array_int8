#=============================================================================
# 06v_viafix.tcl - PVS-driven ECO: stacked-via rule VIAk.X.3_VIAk.X.4 (L-38)
#                  and PVS process antenna ANT.* (L-41, buffer at mid-length),
#                  INVX6LVT swap (L-44)
#
# The gpdk045 PVS deck needs >= 2 vias common to every level of a 6-metal
# stack (M1..M6, M2..M7, M3..M8). Innovus check_drc does not know this rule.
# After the clock was moved to Metal3..Metal5 (05_cts.tcl), 36 PVS errors
# were left, all on signal nets (via_probe.tcl). Here:
#   1. read the error points written by run_pvs_drc.sh (viastack_pts.txt)
#   2. nets whose vias at a point cover >= 5 cut levels = the stacked net
#   3. those nets: top routing layer Metal5 (hard), delete routes, route_eco
#   4. opt_design -post_route -drv (Metal5 limit adds max_tran)
#   5. route_eco -fix_drc until clean (max 3 passes), checks, gate
# Repeat 06v + 07 + PVS DRC until the PVS point list is empty
# in : results/sa_06_route.enc + pvs/drc_prefill/viastack_pts.txt
# out: results/sa_06_route.enc (overwritten), reports/route/06v/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(route)
apply_dont_use
set R [file join $RPT route 06v]
file mkdir $R
set_db design_flow_effort extreme
set_db route_detail_use_multi_cut_via_effort high
set_db route_detail_fix_antenna true

proc drc_count {f} {
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {[string match "*No DRC violations were found*" $txt]} { return 0 }
    if {[regexp {Total Violations\s*:\s*(\d+)} $txt -> n]} { return $n }
    return -1
}

#---------------- 1-2. stacked nets at the PVS points --------------------------
set ptsf [expr {[info exists ::env(PTS)] ? $::env(PTS) : [file join $RUN pvs drc_prefill viastack_pts.txt]}]
set fh [open $ptsf r]; set pts [split [string trim [read $fh]] "\n"]; close $fh
puts "VIAFIX_POINTS = [llength $pts] from $ptsf"
set nets {}
foreach l $pts {
    lassign $l rule x y
    set box [list [expr {$x-0.3}] [expr {$y-0.3}] [expr {$x+0.4}] [expr {$y+0.4}]]
    array unset lv
    foreach v [get_obj_in_area -areas $box -obj_type via] {
        set n [get_db $v .net.name]
        if {[regexp {^M(\d+)_M(\d+)} [get_db $v .via_def.name] -> top bot]} { set lv($n,$bot) 1 }
    }
    array unset cnt
    foreach k [array names lv] { lassign [split $k ,] n b; incr cnt($n) }
    foreach n [array names cnt] { if {$cnt($n) >= 5} { lappend nets $n } }
}
set nets [lsort -unique $nets]
puts "VIAFIX_NETS = [llength $nets]: $nets"
set fo [open [file join $R viafix_nets.txt] w]; puts $fo [join $nets "\n"]; close $fo

#---------------- 3. limit to Metal5, reroute -----------------------------------
foreach n $nets {
    set_route_attributes -nets $n -top_preferred_routing_layer 5 -preferred_routing_layer_effort hard
}
# PVS antenna points (L-41), from the contact-based diode run
# (pvs/ant_cont/ant_pts.txt): the net owning a wire of the rule's layer at the
# point. Every such net has 1 small gate and a long wire on one layer (ratio
# 478-702 > 475): a buffer at mid-length halves the metal seen by each gate.
set antf [expr {[info exists ::env(ANT_PTS)] ? $::env(ANT_PTS) : [file join $RUN pvs ant_cont ant_pts.txt]}]
set anets {}
if {[file exists $antf]} {
    set fh [open $antf r]; set apts [split [string trim [read $fh]] "\n"]; close $fh
    foreach l $apts {
        lassign $l rule x y
        if {$x eq "" || ![regexp {\.M(\d+)$} $rule -> k]} continue
        # the point is the first vertex of the error polygon: box to the upper right
        set box [list [expr {$x-0.1}] [expr {$y-0.1}] [expr {$x+0.2}] [expr {$y+0.2}]]
        foreach w [get_obj_in_area -areas $box -obj_type wire] {
            if {[get_db $w .layer.name] eq "Metal$k"} { lappend anets [get_db $w .net.name] }
        }
    }
    set anets [lsort -unique $anets]
    puts "ANTFIX_POINTS = [llength $apts] from $antf"
}
puts "ANTFIX_NETS = [llength $anets]: $anets"
set fo [open [file join $R antfix_nets.txt] w]; puts $fo [join $anets "\n"]; close $fo
# -relative_distance_to_sink works on 1-sink nets only (IMPOPT-3135): nets
# with more sinks get the buffer at the middle of driver and sink centroid
# numbering goes on from the ANTBUF_* of earlier 06v runs (names unique)
set old [get_db insts -if {.base_name == ANTBUF_*}]   ;# hierarchical names: u_csr/ANTBUF_4
# from the highest index, not the count: opt can delete an ANTBUF (06s run:
# 6 left with ANTBUF_8 and ANTBUF_10 among them, IMPOPT-6218 name exists)
set i 0
foreach o $old { if {[regexp {ANTBUF_(\d+)$} [get_db $o .base_name] -> k] && $k > $i} { set i $k } }
foreach n $anets {
    set ld [get_db net:$n .loads]
    set opt [list -relative_distance_to_sink 0.5]
    if {[llength $ld] > 1} {
        lassign [lindex [get_db net:$n .drivers.location] 0] dx dy
        set sx 0.0; set sy 0.0
        foreach p [get_db $ld .location] { lassign $p x y; set sx [expr {$sx + $x}]; set sy [expr {$sy + $y}] }
        set mx [expr {($dx + $sx / [llength $ld]) / 2.0}]; set my [expr {($dy + $sy / [llength $ld]) / 2.0}]
        set opt [list -location [list $mx $my]]
    }
    puts "ANTFIX_NET $n loads=[llength $ld] $opt"
    eco_add_repeater -net $n -cells BUFX2 {*}$opt -name ANTBUF_[incr i] -new_net_name ANTNET_$i
}
set abuf [get_db insts -if {.base_name == ANTBUF_*}]
foreach o $old { set abuf [lsearch -all -inline -not -exact $abuf $o] }
puts "ANTFIX_BUFFERS = [llength $abuf] (earlier runs: [llength $old])"
if {[llength $abuf] != [llength $anets]} { error "06v_viafix: [llength $abuf] antenna buffers for [llength $anets] nets" }
# both halves of each split net are routed again (no old long wire left)
set anets [lsort -unique [concat $anets [get_db $abuf .pins.net.name]]]
if {$anets ne {}} { delete_routes -net $anets }
# INVX6LVT -> INVX6 (same footprint and pins; the INVX6LVT GDS fails PVS
# NLVT.X.2 / PLVT.X.2, L-44). apply_dont_use keeps opt from using it again.
set inv6 [get_db [get_db insts -if {.base_cell.name == INVX6LVT}] .name]
puts "INVX6LVT_SWAP = [llength $inv6]"
if {$inv6 ne {}} { eco_update_cell -insts $inv6 -cells INVX6 }
if {$nets ne {}} { delete_routes -net $nets }
# route_eco also routes the nets split by the antenna buffers
if {$nets ne {} || $anets ne {}} { route_eco }
# the Metal5 limit lengthens some nets: first 06v run left max_tran on 7 nets
# (93 terms, -0.075 ns) in 07_finish; fix DRV here, before the DRC clean-up
set_db opt_hold_target_slack 0.03
opt_design -post_route -drv -report_dir [file join $R opt_drv] -report_prefix sa_06v_drv
# the SVT INVX6 is slower than INVX6LVT: setup/hold opt after the swap
if {$inv6 ne {}} {
    opt_design -post_route -setup -hold -report_dir [file join $R opt_inv6] -report_prefix sa_06v_inv6
}

#---------------- 4. DRC clean-up + checks ---------------------------------------
for {set i 1} {$i <= 3} {incr i} {
    set f [file join $R drc_eco_$i.rpt]
    check_drc -limit 100000 -out_file $f
    set n [drc_count $f]
    puts "DRC_ECO_PASS $i before = $n"
    if {$n == 0} break
    route_eco -fix_drc
}
check_drc -limit 100000 -out_file [file join $R drc.rpt]
check_connectivity -type regular -out_file [file join $R connectivity.rpt]
check_antenna -out_file [file join $R antenna.rpt]
check_place [file join $R check_place.rpt]
write_db $DB(route)
time_design -post_route -expanded_views -drv_report -report_dir [file join $R timing] -report_prefix sa_06v
time_design -post_route -hold -expanded_views -report_dir [file join $R timing] -report_prefix sa_06v

set nd [drc_count [file join $R drc.rpt]]
set fh [open [file join $R connectivity.rpt] r]; set ct [read $fh]; close $fh
set no [expr {[string match "*Found no problems or warnings*" $ct] ? 0 : 1}]
set fh [open [file join $R antenna.rpt] r]; set at [read $fh]; close $fh
set na 0; regexp {Total number of process antenna violations:\s*(\d+)} $at -> na
set n_inv6 [llength [get_db insts -if {.base_cell.name == INVX6LVT}]]
puts "VIAFIX_GATE drc=$nd conn_problems=$no antenna=$na invx6lvt=$n_inv6"
if {$nd != 0 || $no != 0 || $na != 0 || $n_inv6 != 0} { error "06v_viafix gate failed" }
puts "STAGE_06v_VIAFIX_DONE"
