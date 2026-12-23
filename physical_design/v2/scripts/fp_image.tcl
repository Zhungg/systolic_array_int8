read_db $::env(IDB)
foreach c {{gui_set_main_window_geometry 0 0 1600 1200} {win_set_geometry 0 0 1600 1200}} { if {[catch {eval $c} e]} { puts "GEOM_FAIL {$c}: $e" } else { puts "GEOM_OK {$c}" } }
gui_fit
foreach v {{-format PNG -width 1400 -height 1400} {-format PNG}} {
  if {[catch {gui_dump_picture $::env(IOUT) {*}$v} e]} { puts "DUMP_FAIL {$v}: $e" } else { puts "DUMP_OK {$v}"; break }
}
exit
