#=============================================================================
# 03_power.tcl - sa_top v2 power grid (S5c, plan agreed 2026-12-23)
#
#   core ring : Metal11 top/bottom (H), Metal10 left/right (V),
#               width 2.0, spacing 0.5, offset 0.5 um (as v1); the ring needs
#               2 x 2.0 + 0.5 + 0.5 = 5.0 um of the 6.0 um core-to-die margin
#   stripes   : VDD/VSS pairs, 1.0 um wide, 1.5 um apart, every 20 um
#               Metal10 vertical (as v1) + Metal11 horizontal (new in v2,
#               custom GDS map has Metal10/11). Metal11 stripes only via down
#               to Metal10, so they do not drop stacks onto the Metal1 rails.
#   follow-pins: Metal1 rails, route_special -connect core_pin to the stripes
#
# Every *_ option is set before the action (power-planning rule), and each
# step is followed by check_drc on the special nets (reports/power/).
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(fp)
apply_dont_use
set R [file join $RPT power]
file mkdir $R

proc pg_drc {tag} {
    upvar R R
    set f [file join $R drc_$tag.rpt]
    check_drc -limit 10000 -out_file $f
    # read the verdict from the report: get_db markers also holds the
    # IMPVFC-94 dangling-wire markers of route_special (first run printed 692)
    set fh [open $f r]; set txt [read $fh]; close $fh
    if {[string match "*No DRC violations were found*" $txt]} {
        puts "PG_DRC_$tag = clean"
    } else {
        regexp {Total Violations\s*:\s*(\d+)} $txt -> n
        puts "PG_DRC_$tag = [expr {[info exists n] ? $n : {see report}}] violations"
    }
}
proc pg_wires {tag} { if {[catch {pg_wires_body $tag} e]} { puts "NOTE pg_wires: $e" } }
proc pg_wires_body {tag} {
    foreach n {VDD VSS} {
        set w [get_db net:$n .special_wires]
        set by {}
        foreach l [lsort -unique [get_db $w .layer.name]] {
            lappend by "$l=[llength [get_db $w -if ".layer.name == $l"]]"
        }
        puts "PG_WIRES_$tag $n total=[llength $w] $by vias=[llength [get_db net:$n .special_vias]]"
    }
}

# Stylus names of the add_rings / add_stripes options in this release
# (attribute names checked in the log of the first run; add_rings_* / add_stripes_* below are accepted)

#---------------- 1. core ring ------------------------------------------------
set_db add_rings_target default
set_db add_rings_extend_over_row 0
set_db add_rings_ignore_rows 0
set_db add_rings_avoid_short 0
set_db add_rings_skip_shared_inner_ring none
set_db add_rings_stacked_via_top_layer Metal11
set_db add_rings_stacked_via_bottom_layer Metal1
set_db add_rings_via_using_exact_crossover_size 1
set_db add_rings_orthogonal_only true
set_db add_rings_skip_via_on_pin { standardcell }
set_db add_rings_skip_via_on_wire_shape { noshape }

add_rings -nets {VDD VSS} -type core_rings -follow core \
    -layer  {top Metal11 bottom Metal11 left Metal10 right Metal10} \
    -width  {top 2.0 bottom 2.0 left 2.0 right 2.0} \
    -spacing {top 0.5 bottom 0.5 left 0.5 right 0.5} \
    -offset {top 0.5 bottom 0.5 left 0.5 right 0.5} \
    -center 0 -threshold 0 -jog_distance 0 -snap_wire_center_to_grid none
pg_wires ring
pg_drc ring

#---------------- 2. Metal10 vertical stripes (as v1) -------------------------
set_db add_stripes_stacked_via_top_layer Metal11
set_db add_stripes_stacked_via_bottom_layer Metal1
add_stripes -nets {VDD VSS} -layer Metal10 -direction vertical \
    -width 1.0 -spacing 1.5 -set_to_set_distance 20 \
    -start_from left -start_offset 5 -stop_offset 0 \
    -switch_layer_over_obs false -max_same_layer_jog_length 2 \
    -pad_core_ring_top_layer_limit Metal11 -pad_core_ring_bottom_layer_limit Metal1 \
    -block_ring_top_layer_limit Metal11 -block_ring_bottom_layer_limit Metal1 \
    -use_wire_group 0 -snap_wire_center_to_grid none
pg_wires m10
pg_drc m10

#---------------- 3. Metal11 horizontal stripes (new) -------------------------
set_db add_stripes_stacked_via_top_layer Metal11
set_db add_stripes_stacked_via_bottom_layer Metal10
add_stripes -nets {VDD VSS} -layer Metal11 -direction horizontal \
    -width 1.0 -spacing 1.5 -set_to_set_distance 20 \
    -start_from bottom -start_offset 5 -stop_offset 0 \
    -switch_layer_over_obs false -max_same_layer_jog_length 2 \
    -pad_core_ring_top_layer_limit Metal11 -pad_core_ring_bottom_layer_limit Metal10 \
    -block_ring_top_layer_limit Metal11 -block_ring_bottom_layer_limit Metal10 \
    -use_wire_group 0 -snap_wire_center_to_grid none
pg_wires m11
pg_drc m11

#---------------- 4. Metal1 follow-pins (as v1) -------------------------------
set_db route_special_via_connect_to_shape { stripe }
route_special -connect {core_pin} -nets {VDD VSS} \
    -layer_change_range {Metal1 Metal11} -core_pin_target {stripe} \
    -allow_jogging 1 -allow_layer_change 1 \
    -crossover_via_layer_range {Metal1 Metal11} \
    -target_via_layer_range {Metal1 Metal11}
pg_wires fp
pg_drc fp

#---------------- 5. checks ---------------------------------------------------
check_connectivity -type special -nets {VDD VSS} -check_pg_ports \
    -out_file [file join $R pg_connectivity.rpt]
check_floorplan -report_density -out_file [file join $R check_floorplan.rpt]
check_pin_assignment -out_file [file join $R check_pin_assignment.rpt]

write_db $DB(pwr)
puts "STAGE_03_POWER_DONE"
