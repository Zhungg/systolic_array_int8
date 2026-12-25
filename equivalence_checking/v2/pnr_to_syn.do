// pnr_to_syn.do - Conformal LEC: Genus scan netlist (golden) vs routed Innovus
// netlist (revised), S7f. Run by equivalence_checking/v2/run_lec_pnr.sh, which
// sets the environment variables below.
//   golden : synthesis/v2_runs/<SYN_TAG>/outputs/sa_top_v2_dft.v (SVT only)
//   revised: physical_design/v2_runs/<RUN_TAG>/results/sa_top_postroute.v
//            (07: multi-Vt swaps, CTS buffers / ICG clones, hold and DRV
//            buffers, ANTBUF antenna repeaters, scan chains reordered)
// Libraries: SVT + the LVT/HVT liberty copies with unique library names
// (make_mvt_libs.sh, L-36), slow corner, read for both sides.
// Same test-signal setup as the Genus dofiles (define_test_signal -lec_value):
// scan_en = 0, test_mode = 0, scan outputs ignored (the scan order changes
// in Innovus, the functional logic must not).
set log file $LEC_LOG -replace
usage -auto -elapse
set parallel option -threads 1,4 -norelease_license
read library -liberty -both $LIB_SVT $LIB_LVT $LIB_HVT
read design -verilog95 -golden  -root sa_top $NET_SYN
read design -verilog95 -revised -root sa_top $NET_PNR
set flatten model -seq_constant
set flatten model -seq_constant_x_to 0
set flatten model -gated_clock
add pin constraints 0 scan_en   -both
add pin constraints 0 test_mode -both
add ignored outputs scan_out_0 scan_out_1 scan_out_2 scan_out_3 scan_out_4 scan_out_5 scan_out_6 scan_out_7 scan_out_8 -both
set system mode lec
report unmapped points -summary
add compared points -all
compare
report compare data -summary
report verification
report statistics
exit -force
