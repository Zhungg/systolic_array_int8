# ant_probe6.tcl - what Innovus has at PVS antenna points with no Metal4 wire (diagnosis, L-41)
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db $DB(final) -lef_files [lef_list]
foreach {x y} {57.260 446.340 112.660 456.600 157.860 529.560 297.860 548.610} {
    set box [list [expr {$x-0.05}] [expr {$y-0.05}] [expr {$x+0.15}] [expr {$y+0.15}]]
    puts "POINT $x $y"
    foreach t {wire special_wire patch_wire via special_via pin inst} {
        foreach o [get_obj_in_area -areas $box -obj_type $t] {
            set ln {}; catch {set ln [get_db $o .layer.name]}
            set nn {}; catch {set nn [get_db $o .net.name]}
            set nm {}; catch {set nm [get_db $o .name]}
            set bc {}; catch {set bc [get_db $o .base_cell.name]}
            set vd {}; catch {set vd [get_db $o .via_def.name]}
            set st {}; catch {set st [get_db $o .status]}
            puts "  OBJ $t layer=$ln net=$nn name=$nm cell=$bc via=$vd status=$st rect=[catch {get_db $o .rect} r; set r]"
        }
    }
}
# gate area in LEF for the clock pins of the flagged nets
foreach c {SDFFQX1 SDFFQX1HVT SDFFQXLHVT SDFFQX2 CLKBUFX8LVT CLKBUFX12LVT} {
    foreach p [get_db base_cell:$c .base_pins] {
        if {[get_db $p .base_name] in {CK A SI}} {
            puts "LEFGATE $c/[get_db $p .base_name] [get_db $p .antenna_gate_area] [catch {get_db $p .antenna_model} m; set m]"
        }
    }
}
puts "ANT_PROBE6_DONE"
