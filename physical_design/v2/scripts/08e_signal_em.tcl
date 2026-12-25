#=============================================================================
# 08e_signal_em.tcl - signal (AC) electromigration check in Innovus (S7g)
#   check_ac_limits: Irms / Ipeak / Iavg of every signal net against the
#   em_model of the PDK ICT (EM-only copy, L-54), net frequency from the
#   default activity (input 0.2, period = clk, as the Voltus runs), 125 C.
#   Report only: no fix_ac_limit_violations here.
# in : results/sa_07_final.enc
# out: reports/em/signal_em.rpt
#=============================================================================
source [file join $::env(PROJ_ROOT) physical_design v2 scripts voltus_common.tcl]
read_db $DB(final)
set R [file join $RPT em]
file mkdir $R
set_default_switching_activity -input_activity 0.2 -period $::env(CLK_PERIOD)
propagate_activity -set_net_frequency true
set_db check_ac_limit_ict_em_models [em_ict_file [file join $::env(GPDK) ict GPDK045_rcworst.ict] [file join $VD GPDK045_rcworst_em.ict]]
set_db check_ac_limit_use_qrc_tech true
set_db check_ac_limit_em_temperature $TEMP
set_db check_ac_limit_out_file [file join $R signal_em.rpt]
check_ac_limits
puts "STAGE_08e_SIGNAL_EM_DONE"
