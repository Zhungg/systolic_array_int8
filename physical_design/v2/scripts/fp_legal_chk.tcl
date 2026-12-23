#=============================================================================
# fp_legal_chk.tcl - floorplan review: why check_place reports overlaps after
#   place_opt_design (IMPOPT-7329), and what a place_detail does to them
#   reads results/trial_placeopt.enc, writes reports/fp_review/legal/
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts common.tcl]
read_db [file join $RES trial_placeopt.enc]
set R [file join $RPT fp_review legal]
file mkdir $R
# attributes that can switch off the final legalisation
foreach a [get_db -category place attributes *place_detail*] { puts "ATTR $a = [get_db [file tail $a]]" }
foreach a [get_db attributes *opt*place*]                    { catch {puts "ATTR $a = [get_db [file tail $a]]"} }
# a few overlapping cells: where, what
foreach i {FE_OFC2892_irq FE_OFC2748_scan_en FE_OFC1813_c_data_14} {
    catch {puts "INST $i [get_db inst:$i .base_cell.name] [get_db inst:$i .location] [get_db inst:$i .place_status]"}
}
check_place [file join $R check_place_before.rpt]
place_detail
check_place [file join $R check_place_after.rpt]
time_design -pre_cts -drv_report -report_dir [file join $R timing] -report_prefix sa_legal
puts "FP_LEGAL_CHK_DONE"
