#=============================================================================
# 02_floorplan.tcl - sa_top v2: core size and pin placement (S5b)
#
# Core: aspect 1.0, utilisation UTIL (0.60 agreed 2026-12-23, as v1), 6 um
# core-to-die margin for the power ring (03_power). No macros, no placement
# constraints in the first run (GigaPlace places the array freely).
#
# Pins follow the dataflow of sa_array (agreed 2026-12-23):
#        LEFT   : a_data[63:0], a_valid, a_bank, a_ready   (A rows move right)
#        TOP    : w_data[63:0], w_valid, w_bank, w_ready   (weights load from the top)
#        BOTTOM : c_data[255:0], c_valid, c_ready          (results leave at the bottom)
#        RIGHT  : APB, irq, clk, PCLK, resets, test_mode, scan_en, scan_in/out_0..8
# Layers as v1: horizontal Metal3 on left/right, vertical Metal4 on top/bottom.
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(init)
apply_dont_use

set util $::env(UTIL)
puts "FLOORPLAN aspect 1.0 util $util margin 6.0"
create_floorplan -site CoreSite -core_density_size [list 1.0 $util 6.0 6.0 6.0 6.0]

#---------------- pin groups --------------------------------------------------
set left {}; set top {}; set bottom {}; set right {}
foreach p [get_db ports .name] {
    if       {[regexp {^a_data\[[0-9]+\]$} $p] || $p in {a_valid a_bank a_ready}} { lappend left   $p
    } elseif {[regexp {^w_data\[[0-9]+\]$} $p] || $p in {w_valid w_bank w_ready}} { lappend top    $p
    } elseif {[regexp {^c_data\[[0-9]+\]$} $p] || $p in {c_valid c_ready}}        { lappend bottom $p
    } else                                                                         { lappend right  $p }
}
puts "PINS left=[llength $left] top=[llength $top] bottom=[llength $bottom] right=[llength $right] total=[llength [get_db ports]]"

# buses by index (bit 0 .. bit n in sequence), scalar control pins after the bus
proc by_index {lst} {
    return [lsort -command {apply {{a b} {
        regexp {\[([0-9]+)\]} $a -> ia; regexp {\[([0-9]+)\]} $b -> ib
        if {![info exists ia]} {set ia 100000}; if {![info exists ib]} {set ib 100000}
        return [expr {$ia - $ib}] }}} $lst]
}
# right side: scan in, test controls, clocks + resets in the middle, APB, scan out
proc right_order {lst} {
    set first {}; set mid {}; set apb {}; set last {}
    foreach p $lst {
        if       {[string match scan_in_* $p] || $p in {scan_en test_mode}} { lappend first $p
        } elseif {$p in {clk rst_n PCLK PRESETn}}                         { lappend mid $p
        } elseif {[string match scan_out_* $p]}                           { lappend last $p
        } else                                                            { lappend apb $p }
    }
    set n [expr {[llength $apb] / 2}]
    return [concat [lsort -dictionary $first] [lsort -dictionary [lrange $apb 0 [expr {$n-1}]]] \
                   {clk rst_n PCLK PRESETn} \
                   [lsort -dictionary [lrange $apb $n end]] [lsort -dictionary $last]]
}

#---------------- pin pitch from the real core size ---------------------------
# core box: Stylus attributes as in v1, else die box - 2 x 6 um
set cb {}
foreach q {{current_design .core_bbox} {designs .core_bbox}} {
    if {![catch {set v [get_db {*}$q]}] && [llength [join $v]] >= 4} {
        set cb [lrange [join $v] 0 3]; break
    }
}
if {$cb eq {}} {
    set d [lrange [join [get_db current_design .bbox]] 0 3]
    set cb [list [expr {[lindex $d 0]+6}] [expr {[lindex $d 1]+6}] \
                 [expr {[lindex $d 2]-6}] [expr {[lindex $d 3]-6}]]
    puts "NOTE: core box derived from die box"
}
set core_w [expr {[lindex $cb 2] - [lindex $cb 0]}]
set core_h [expr {[lindex $cb 3] - [lindex $cb 1]}]
# spread each group over ~80 % of its side, snapped to 0.2 um, never below 1.0 um
proc pin_pitch {len n} {
    set p [expr {floor((0.8 * $len / $n) / 0.2) * 0.2}]
    if {$p < 1.0} { set p 1.0 }
    return [format %.1f $p]
}
set sp_left   [pin_pitch $core_h [llength $left]]
set sp_top    [pin_pitch $core_w [llength $top]]
set sp_bottom [pin_pitch $core_w [llength $bottom]]
set sp_right  [pin_pitch $core_h [llength $right]]
puts "CORE = [format %.2f $core_w] x [format %.2f $core_h] um ; pin pitch L/T/B/R = $sp_left / $sp_top / $sp_bottom / $sp_right um"
foreach {side n sp len} [list bottom [llength $bottom] $sp_bottom $core_w right [llength $right] $sp_right $core_h] {
    if {$n * $sp > $len} { error "$side side too short for $n pins at $sp um" }
}

# Bit order (PNR_LOG L-31): -spread_direction clockwise places the list from
# bottom to top on the LEFT side, left to right on TOP, right to left on
# BOTTOM. The array has row 0 at the top (partial sums flow down) and
# column 0 at the left, so:
#   LEFT   : a_data row 0 (bits 7:0) at the top    -> list reversed
#   TOP    : w_data column 0 (bits 7:0) at the left -> list as is
#   BOTTOM : c_data column 0 (bits 31:0) at the left -> list reversed
edit_pin -pin [lreverse [by_index $left]] -side Left -layer Metal3 -spread_type center \
    -spacing $sp_left   -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin [by_index $top]        -side Top    -layer Metal4 -spread_type center \
    -spacing $sp_top    -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin [lreverse [by_index $bottom]] -side Bottom -layer Metal4 -spread_type center \
    -spacing $sp_bottom -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin [right_order $right]   -side Right  -layer Metal3 -spread_type center \
    -spacing $sp_right  -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin

#---------------- checks + outputs --------------------------------------------
set R [file join $RPT floorplan]
file mkdir $R
check_floorplan -report_density -out_file [file join $R check_floorplan.rpt]
check_pin_assignment -out_file [file join $R check_pin_assignment.rpt]
set die [lrange [join [get_db current_design .bbox]] 0 3]
puts "DIE  = [format %.2f [expr {[lindex $die 2]-[lindex $die 0]}]] x [format %.2f [expr {[lindex $die 3]-[lindex $die 1]}]] um"
if {[catch {puts "PORT_PLACE_STATUS = [lsort -unique [get_db ports .place_status]]"} e]} { puts "NOTE: port place_status: $e" }
write_io_file [file join $RES sa_pins.io]
if {[catch {write_floorplan [file join $RES sa_02_floorplan.fp]} e]} { puts "NOTE: write_floorplan: $e" }
write_db $DB(fp)
puts "STAGE_02_FLOORPLAN_DONE"
