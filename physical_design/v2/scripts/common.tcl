#=============================================================================
# common.tcl - shared settings for every v2 Innovus stage script (sourced first)
# Based on v1 physical_design/scripts/common.tcl (MMMC=multi branch).
# Environment from physical_design/v2/run_pnr_v2.sh.
#=============================================================================
foreach v {PROJ_ROOT PD_RUN_DIR SYN_RUN_DIR SDC_DIR DESIGN CLK_PERIOD UTIL VT} {
    if {![info exists ::env($v)]} { error "$v is not set. Run through physical_design/v2/run_pnr_v2.sh." }
}
set ROOT   $::env(PROJ_ROOT)
set PD     [file join $ROOT physical_design]
set V2     [file join $PD v2]
set RUN    $::env(PD_RUN_DIR)
set RES    [file join $RUN results]
set RPT    [file join $RUN reports]
set DESIGN $::env(DESIGN)
file mkdir $RES $RPT

# synthesis hand-off (S4a, synthesis/v2/syn_dft.tcl)
set SYN     $::env(SYN_RUN_DIR)
set NETLIST [file join $SYN outputs sa_top_v2_dft.v]
set SCANDEF [file join $SYN outputs sa_top_v2.scandef]
puts "RUN_CONFIG tag=$::env(RUN_TAG) period=$::env(CLK_PERIOD) util=$::env(UTIL) vt=$::env(VT) syn=$SYN"

# 4 of the 12 cores; RAM (9 GB) is the real limit
set_multi_cpu_usage -local_cpu 4

set DB(init)  [file join $RES sa_01_init.enc]
set DB(fp)    [file join $RES sa_02_floorplan.enc]
set DB(pwr)   [file join $RES sa_03_power.enc]
set DB(place) [file join $RES sa_04_place.enc]
set DB(cts)   [file join $RES sa_05_cts.enc]
set DB(route) [file join $RES sa_06_route.enc]
set DB(final) [file join $RES sa_07_final.enc]

# re-applied after every read_db (attribute is not always saved)
proc apply_dont_use {} {
    # OAI32X1 (Assura DRC issue, v1) and, with VT=multi, its LVT/HVT twins
    foreach c [get_db base_cells -if {.name == OAI32X1 || .name == OAI32X1LVT || .name == OAI32X1HVT}] {
        set_db $c .dont_use true
        puts "DONT_USE [get_db $c .name] = [get_db $c .dont_use]"
    }
    # INVX6LVT: the PDK GDS has an extra Nlvt shape inside Nwell and a Plvt
    # shape outside it (PVS NLVT.X.2 / PLVT.X.2, L-44); INVX6, INVX6HVT are clean
    foreach c [get_db base_cells -if {.name == INVX6LVT}] {
        set_db $c .dont_use true
        puts "DONT_USE [get_db $c .name] = [get_db $c .dont_use]"
    }
    apply_timing_mode
}

# LEF list of the run. VT=multi: LVT/HVT macro LEF copies from make_mvt_libs.sh
# with FOREIGN = macro name (L-43). Used by 01_init (read_physical) and by
# read_db -lef_files before write_stream (DBs written before L-43 keep the PDK
# FOREIGN otherwise).
proc lef_list {} {
    set lefs [list $::env(LEF_TECH) $::env(LEF_MACRO)]
    if {$::env(VT) eq "multi"} {
        foreach v {lvt hvt} { lappend lefs [file join $::ROOT physical_design v2_libs gsclib045_${v}_macro.lef] }
    }
    return $lefs
}

# Vt of a cell name (gsclib045 suffix)
proc vt_of {c} {
    if {[string match *LVT $c]} { return LVT }
    if {[string match *HVT $c]} { return HVT }
    return SVT
}

# FILL1 (SVT) instances between two cells of the same non-SVT Vt, as a dict
# LVT|HVT -> inst names. LVT/HVT cells draw Nlvt/Plvt (Nhvt/Phvt) 0.06 um
# outside the cell edge, so such a 0.2 um gap leaves 0.08 um of implant
# spacing (PVS N/P LVT/HVT .SP.1 >= 0.12, L-44). The cell LEF has no implant
# shapes: Innovus does not see it.
proc vt_fill1_gaps {} {
    set d [dict create LVT {} HVT {}]
    foreach f [get_db insts -if {.base_cell.name == FILL1}] {
        lassign [lindex [get_db $f .bbox] 0] x0 y0 x1 y1
        set yc [expr {($y0 + $y1) / 2.0}]
        set l [get_obj_in_area -areas [list [expr {$x0-0.01}] $yc [expr {$x0-0.005}] [expr {$yc+0.005}]] -obj_type inst]
        set r [get_obj_in_area -areas [list [expr {$x1+0.005}] $yc [expr {$x1+0.01}] [expr {$yc+0.005}]] -obj_type inst]
        if {$l eq "" || $r eq ""} continue
        set vl [vt_of [get_db [lindex $l 0] .base_cell.name]]
        set vr [vt_of [get_db [lindex $r 0] .base_cell.name]]
        if {$vl eq $vr && $vl ne "SVT"} { dict lappend d $vl [get_db $f .name] }
    }
    return $d
}

# OCV + CPPR from the start, flat +-5 % cell derate on every delay corner
# (gsclib045 has no AOCV/LVF). Not in the SDC: Innovus 23.1 ignores
# set_timing_derate in constraint-mode files (TCLCMD-1015, v1 L-08).
proc apply_timing_mode {} {
    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    set dcs [get_db delay_corners .name]
    set_timing_derate -delay_corner $dcs -early 0.95 -cell_delay
    set_timing_derate -delay_corner $dcs -late  1.05 -cell_delay
    puts "TIMING_MODE ocv + cppr both, cell derate early 0.95 / late 1.05 on: $dcs"
}
