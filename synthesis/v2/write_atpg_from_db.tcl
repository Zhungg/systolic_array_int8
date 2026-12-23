#=============================================================================
# write_atpg_from_db.tcl - regenerate the Modus hand-off (test_scripts/) from
# a saved Genus DB, without re-synthesis. Used for the G5 run dft_p2p4, which
# was written before write_dft_atpg was added to syn_dft.tcl.
# Env: DB (Genus DB), SIM_LIB_FUNC (cell Verilog for Modus build_model)
#=============================================================================
read_db $::env(DB)
write_dft_atpg -library $::env(SIM_LIB_FUNC)
puts "WRITE_ATPG_DONE"
exit
