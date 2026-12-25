# Tempus (SSV231, Tempus 23.10-p001_1)

## S6b: signoff STA với SI trên SPEF Quantus (`08t_tempus.tcl`, L-47)

```bash
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 08t     # driver gọi: tempus -stylus -no_gui -batch -files 08t_tempus.tcl -log logs/08t_tempus
```

```tcl
read_mmmc results/sa_07_final.enc/viewDefinition.tcl        ;# có -latency_file của CCOpt cho từng view (L-47)
read_netlist results/sa_top_postroute.v -top sa_top
init_design
apply_timing_mode                                           ;# ocv, cppr both, derate 0.95 / 1.05 (common.tcl)
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
read_spef -rc_corner $c results/spef/sa_top_$c.spef         ;# 4 RC corner
report_annotated_parasitics
set_db delaycal_enable_si true
report_analysis_coverage ; check_timing -verbose
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary -checks {setup hold drv clock} -expand_views
report_timing -late  -max_paths 20 -view <setup view> ; report_timing -early -max_paths 20 -view <hold view>
report_timing -check_type recovery|removal -max_paths 3
report_constraint -all_violators
update_glitch ; report_noise -failure -out_file noise.rpt   ;# ra noise.rpt_<view>
report_timing -late|-early -retime path_slew_propagation -max_paths 50 -nworst 1 -max_slack 0.05 -view <view>   ;# chưa ra path (S6)
report_analysis_summary
```

| Lần | Log | Kết quả |
|---|---|---|
| 1 | `08t_tempus.log` | clock ideal `(I)`, setup −0.031 ns (`reports/signoff/08t_ideal`) |
| 2 | `08t_tempus.log1` | `TCLCMD-1048` khi `set_propagated_clock` |
| 3 | `08t_tempus.log2` | mmmc.tcl + SDC gốc: hold in2reg −0.122 ns ở SS_RCB (`reports/signoff/08t_sdc`) |
| 4 | `08t_tempus.log3/4` | viewDefinition.tcl của DB: **setup −0.058 ns / TNS −0.660 / 32 endpoint**, hold +0.006 ns, max_tran 223 pin −0.002 ns, glitch 0, SPEF 100 % net thật |
| 5 (S6c, `chain_s6d`) | `08t_tempus.log6`, 240 s | **setup +0.010 ns / TNS 0**, hold +0.009 (SCAN) … +0.206 ns (SS_RCB), `all_violators` trống, glitch 0, recovery +1.675 / removal +0.033 ns |
