#=============================================================================
# voltus_common.tcl - shared setup of the v2 Voltus stages 09p/09s/09d/09v (S7)
# Corner of every analysis = setup corner: FUNC_SETUP_VIEW (slow 0.9 V, 125 C,
# RC_WORST_125), signoff SPEF from 08q. IR limit 5 % of VDD (as v1 08_rail.tcl).
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
set VD   [file join $RUN voltus]
set PGV  [file join $VD pgv]
set VIEW FUNC_SETUP_VIEW
set VDD_V 0.9
set TEMP  125
file mkdir $VD

# final DB + signoff SPEF of every RC corner (08q), as 08t_tempus.tcl
# (delay_corner has no .rc_corner attribute, IMPDBTCL-248 in the first 09s
# run); $VIEW = DC_SS_RCW uses RC_WORST_125 (mmmc.tcl)
proc load_design {} {
    global DB RES VIEW
    read_db $DB(final)
    foreach rc [get_db rc_corners .name] {
        set f [file join $RES spef sa_top_$rc.spef]
        if {![file exists $f]} { error "SPEF $f not found: run 08q first" }
        read_spef -rc_corner $rc $f
    }
    puts "VOLTUS_DESIGN view=$VIEW rc_corners=[get_db rc_corners .name]"
}

# voltage sources: the block has no pads; one source at the middle of every
# core-ring segment of the net (Metal11 top/bottom, Metal10 left/right). In
# the SoC the block is fed from the top grid: this is the assumed feed.
proc write_pads {dir} {
    file mkdir $dir
    set die [lrange [join [get_db current_design .bbox]] 0 3]
    set sw_all [get_obj_in_area -obj_type special_wire -areas [list $die]]
    foreach net {VDD VSS} {
        set fo [open [file join $dir sa_$net.pp] w]
        set k 0
        foreach sw $sw_all {
            if {[get_db $sw .net.name] ne $net || [get_db $sw .shape] ne "ring"} continue
            set l [get_db $sw .layer.name]
            if {$l ne "Metal11" && $l ne "Metal10"} continue
            lassign [lrange [join [get_db $sw .rect]] 0 3] x0 y0 x1 y1
            incr k
            puts $fo [format "%s_vsrc%d %.3f %.3f %s" $net $k [expr {($x0 + $x1) / 2.0}] [expr {($y0 + $y1) / 2.0}] $l]
        }
        close $fo
        puts "PADS $net = $k"
        if {$k == 0} { error "no core-ring shape found for $net" }
    }
}

# EM rules for -ict_em_models: the EM parser does not take the full PDK ICT
# (first 09s run: "syntax error, unexpected WORD ... Near token: diffusion"
# at line 11, EM skipped). Copy of the process block + every conductor / via
# block reduced to its em_model; the PDK file is only read.
proc em_ict_file {src dst} {
    set fi [open $src r]; set fo [open $dst w]
    set top ""; set in_em 0; set n 0
    while {[gets $fi l] >= 0} {
        if {$top eq "" && [regexp {^(process|conductor|via|diffusion|dielectric)\s+("[^"]+")\s*\{} $l -> kind name]} {
            set top $kind
            if {$kind eq "process"} { puts $fo $l } elseif {$kind in {conductor via}} { set hdr "$kind $name \{"; set em {} }
            continue
        }
        if {$top eq ""} continue
        if {$in_em} {
            append em "$l\n"
            if {[regexp {^\s*\}\s*$} $l]} { set in_em 0 }
            continue
        }
        if {[regexp {^\s*em_model\s*\{} $l]} { set in_em 1; append em "$l\n"; continue }
        if {[regexp {^\}\s*$} $l]} {
            if {$top eq "process"} { puts $fo $l }
            if {$top in {conductor via} && $em ne ""} { puts -nonewline $fo "$hdr\n$em\}\n"; incr n }
            set top ""
            continue
        }
        if {$top eq "process"} { puts $fo $l }
    }
    close $fi; close $fo
    puts "EM_ICT $dst: $n layers with em_model"
    if {$n == 0} { error "no em_model found in $src" }
    return $dst
}

# PGV libraries from 09p
proc pgv_libs {} {
    global PGV
    set libs {}
    foreach lib {techonly stdcells} {
        set cl [concat [glob -nocomplain [file join $PGV $lib *.cl]] [glob -nocomplain [file join $PGV $lib * *.cl]]]
        if {$cl eq ""} { error "no PGV .cl in [file join $PGV $lib]: run 09p first" }
        lappend libs [lindex $cl 0]
    }
    puts "PGV_LIBS = $libs"
    return $libs
}

# nets, domain, pads, power data (current files of the power run: first dir
# of $pdirs that has them; static power wrote them next to the report_power
# -out_file, dynamic power into power_output_dir, VOLTUS-1322 in both runs)
proc rail_common {padir pdirs kind} {
    set pdir ""
    foreach d $pdirs { if {[file exists [file join $d ${kind}_VDD.ptiavg]]} { set pdir $d; break } }
    if {$pdir eq ""} { error "no ${kind}_VDD.ptiavg in $pdirs" }
    puts "RAIL_POWER_DATA $kind from $pdir"
    global VDD_V
    set_pg_nets -net VDD -voltage $VDD_V -threshold [expr {0.95 * $VDD_V}]
    set_pg_nets -net VSS -voltage 0.0    -threshold [expr {0.05 * $VDD_V}]
    set_rail_analysis_domain -domain_name ALL -power_nets VDD -ground_nets VSS
    set_power_pads -reset
    set_power_pads -net VDD -format xy -file [file join $padir sa_VDD.pp]
    set_power_pads -net VSS -format xy -file [file join $padir sa_VSS.pp]
    set_power_data -reset
    set_power_data -format current [list [file join $pdir ${kind}_VDD.ptiavg] [file join $pdir ${kind}_VSS.ptiavg]]
}
