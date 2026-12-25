# Innovus Implementation System (v2)

- **Phiên bản:** `Cadence Innovus 23.11-s109_1` (header của report). Lệnh là `innovus23`, giao diện Stylus (`-stylus`). License `Innovus_Impl_System`.
- **Flow v1** (`physical_design/run_pnr.sh`, `physical_design/scripts/`) giữ nguyên. v2 dùng thư mục riêng:

| File | Vai trò |
|---|---|
| `physical_design/v2/run_pnr_v2.sh` | Driver theo stage. Sinh SDC (stage 01), chạy Innovus batch, kiểm `STAGE_xx_DONE` trên log mới nhất (L-02), và **fail nếu log có `**ERROR`** (L-29). |
| `physical_design/v2/scripts/common.tcl` | Đường dẫn hand-off (`sa_top_v2_dft.v`, `sa_top_v2.scandef`), `set_multi_cpu_usage -local_cpu 4`, `OAI32X1 dont_use`, OCV + CPPR + derate ±5%. |
| `physical_design/v2/scripts/mmmc.tcl` | 2 view setup + 6 view hold, cùng corner với v1 `MMMC=multi`. |
| `physical_design/v2/scripts/01_init.tcl` | Import và các report kiểm tra. |
| `physical_design/v2/scripts/02_floorplan.tcl` | Core, pin, các report kiểm tra. |
| `constraints/v2/gen_sdc_v2.sh` | `SDC_TOOL=innovus` sinh `sa_top_v2_func.sdc`, `sa_top_v2_func_dft.sdc`, `sa_top_v2_scan.sdc`. |

- **Lệnh chạy:**
  ```bash
  RUN_TAG=p3p4_u60 bash physical_design/v2/run_pnr_v2.sh 01 02
  # mặc định: SYN_TAG=s4a_p3p4 CLK_PERIOD=3.4 PCLK_PERIOD=10.0 UTIL=0.60
  # bên trong, cho từng stage:
  SDC_TOOL=innovus bash constraints/v2/gen_sdc_v2.sh <run>/constraints        # chỉ ở stage 01
  innovus23 -stylus -no_gui -batch -files physical_design/v2/scripts/<nn>_<name>.tcl -log logs/<nn>_<name> </dev/null
  ```
  Run dir: `physical_design/v2_runs/p3p4_u60/{constraints,logs,results,reports}`.
- **Cú pháp đã kiểm bằng `help`** (Innovus 23.1, batch): `check_design`, `check_timing`, `check_pin_assignment`, `check_floorplan`, `report_timing_summary`, `time_design`, `report_analysis_coverage`, `check_timing_library_consistency`, `set_max_delay`, `set_clock_groups`, `report_timing`.

## S5a: import (`01_init.tcl`)

### Lệnh, chép nguyên văn

```tcl
set_db init_power_nets  {VDD}
set_db init_ground_nets {VSS}
read_mmmc [file join $V2 scripts mmmc.tcl]
read_physical -lef [list $::env(LEF_TECH) $::env(LEF_MACRO)]
read_netlist $NETLIST -top $DESIGN            ;# synthesis/v2_runs/s4a_p3p4/outputs/sa_top_v2_dft.v
init_design
set_db design_process_node 45
apply_dont_use                                ;# OAI32X1 dont_use + OCV/CPPR + set_timing_derate -early 0.95 / -late 1.05 -cell_delay
connect_global_net VDD -type pg_pin -pin_base_name VDD -inst_base_name *
connect_global_net VSS -type pg_pin -pin_base_name VSS -inst_base_name *
connect_global_net VDD -type tie_hi
connect_global_net VSS -type tie_lo
# kiểm tra -> reports/init/
check_design -type {netlist library timing} -out_file reports/init/check_design.rpt
check_timing_library_consistency      > reports/init/check_lib_consistency.rpt
check_timing -verbose                 > reports/init/check_timing.rpt
report_analysis_coverage              > reports/init/analysis_coverage.rpt
time_design -pre_place -path_report -slack_report -num_paths 10 -report_dir reports/init/timing -report_prefix sa_init
report_timing_summary -checks {setup} -expand_views > reports/init/timing_summary.rpt
report_timing -from [get_clocks clk]  -to [get_clocks pclk] -max_paths 3 -view FUNC_SETUP_VIEW > reports/init/cdc_clk_to_pclk.rpt
report_timing -from [get_clocks pclk] -to [get_clocks clk]  -max_paths 3 -view FUNC_SETUP_VIEW > reports/init/cdc_pclk_to_clk.rpt
write_db results/sa_01_init.enc
```

MMMC (`mmmc.tcl`):
- `create_library_set` LIB_SLOW/LIB_FAST → `create_timing_condition` TC_SLOW/TC_FAST.
- `create_constraint_mode`:
  - FUNC_MODE = `sa_top_v2_func.sdc` + `sa_top_v2_func_dft.sdc`.
  - SCAN_MODE = `sa_top_v2_scan.sdc`.
- `create_rc_corner`: RC_WORST_125 / RC_BEST_0 / RC_WORST_0 / RC_BEST_125 (qrcTechFile rcworst/rcbest).
- `create_delay_corner`: DC_SS_RCW / DC_FF_RCB / DC_FF_RCW / DC_SS_RCB.
- 8 view, rồi `set_analysis_view -setup {FUNC_SETUP_VIEW SCAN_SETUP_VIEW} -hold {6 view}`.

SDC Innovus (`gen_sdc_v2.sh`, `SDC_TOOL=innovus`):
- **CDC:**
  - `set_max_delay 10.0 -ignore_clock_latency -from [get_clocks clk] -to [get_clocks pclk]` và `set_max_delay 3.4 -ignore_clock_latency -from [get_clocks pclk] -to [get_clocks clk]`.
  - `set_false_path -hold` theo cả hai chiều. Lý do dùng `-ignore_clock_latency` thay cho `-datapath_only`: xem L-29.
- **`sa_top_v2_func_dft.sdc`:** `set_case_analysis 0 [get_ports scan_en]`, false path từ `scan_in_*` và tới `scan_out_*`.
- **`sa_top_v2_scan.sdc`:**
  - Shift 50 ns: `sclk` (clk) và `spclk` (PCLK), khai báo `set_clock_groups -asynchronous`.
  - `scan_en = 1`, `test_mode = 1`.
  - I/O delay 10% cho `scan_in/out`; chain 8 tính theo `spclk`.
  - Port chức năng: false path.

### Kết quả (run `p3p4_u60`, log `logs/01_init.log1`, 76 s, peak khoảng 2.3 GB)

| Mục | Kết quả |
|---|---|
| Netlist | `INSTANCES = 56270`, `PORTS = 498`, `NETS = 64365`. Khớp Genus (56270 cell, 498 port). |
| SDC | `Reading of timing constraints file ... completed` với 0 error sau khi sửa L-29. Log không còn `**ERROR`. |
| View | Đủ 8 view: FUNC/SCAN × SETUP, HOLD, HOLD_FF_RCW, HOLD_SS_RCB. |
| `time_design -pre_place` | Setup WNS **+0.369 ns** (reg2reg), reg2cgate +1.922, default +1.351, 0 đường vi phạm. Đường xấu nhất: `u_core/cfg_reg[398]` tới `u_outbuf/c_data_reg[220]` (shift/clamp P4). Density 70.005%. |
| CDC | `cdc_clk_to_pclk`: `MET (9.506 ns) Path Delay Check` (`cmd_ack_tgl_reg` tới `u_sync_cmd_ack/sync_ff1_reg[0]`). `cdc_pclk_to_clk`: `MET (2.895 ns)` (`u_csr/cmd_op_reg[0]` tới `u_core/cmd_q_reg[0]`). |
| `report_timing_summary` | Group `Async` −4.572 ns, 615 endpoint (xem nhận xét). Các group khác dương. SCAN_SETUP_VIEW +44.276 ns. |
| `check_design` | Toàn bộ là warning: `CHKLIBRARY-2` ×96 (cell thư viện), `CHKNETLIST-1` ×328 (hpin không có driver, ví dụ `ps_in` của PE hàng 0, vốn là hằng), `CHKNETLIST-12` ×33 (`ph_q_reg[32]/RN` là hằng), `CHKNETLIST-5` ×2 (`PADDR[1:0]` không có tải, vì địa chỉ theo word), `CHKNETLIST-6` ×530 (hpin không có tải), `CHKNETLIST-8` ×23 (output cell không có tải, ví dụ CO/S của bộ cộng). |
| `check_timing` | `ideal_clock_waveform` 4 (bình thường trước CTS), `no_input_delay` 193 (`rst_n`, và `scan_in_*` trong FUNC; port chức năng trong SCAN, đều là false path), `uncons_endpoint` 17696 ở FUNC / 19994 ở SCAN. |
| Warning trong log | `TECHLIB-302` ×20 (DECAP/FILL không có function), `IMPFP-3961` ×2 (CornerSite/IOSite), `GLOBAL-100` ×2, `IMPLF-200` ×1 (cell ANTENNA không có `ANTENNAGATEAREA`), `IMPDC-1629` ×1. |

Nhận xét:
- **Async −4.572 ns** là recovery check `u_rst_apb/rst_ff2_reg` tới `u_csr/irq_reg/RN`. Nguyên nhân là net `rst_apb_n` được `u_rst_apb/g24` (OAI21X1) kéo trực tiếp tới **615** chân RN, transition 16.495 ns, delay 10.136 ns. `rst_core_n` có fanout 1229. `time_design -pre_place` coi các net fanout > 100 là ideal (`Setting High Fanout Nets ( > 100 ) as ideal temporarily`), còn `report_timing_summary` thì không. Trước khi place, cây reset chưa có buffer; `place_opt_design` sẽ sửa DRV và buffer nó. **Phải kiểm lại ở stage 04** (recovery/removal ở mọi view).
- Lệnh tìm ra đường này: `report_timing -to [get_pins -hierarchical */RN] -max_paths 1 -view FUNC_SETUP_VIEW`. `report_timing -group Async` không dùng được, vì nhóm này do `time_design` tự tạo (`TA-201`). `report_timing -format {endpoint slack}` không được hỗ trợ (`TCLCMD-981`).
- `uncons_endpoint` khoảng 17.7k ở FUNC: chưa phân loại. Sẽ phân tích bằng `report_analysis_coverage` trước bước CTS.

## S5b: floorplan (`02_floorplan.tcl`)

### Lệnh, chép nguyên văn

```tcl
read_db results/sa_01_init.enc
apply_dont_use
create_floorplan -site CoreSite -core_density_size [list 1.0 0.60 6.0 6.0 6.0 6.0]
# nhóm pin theo luồng dữ liệu (regexp trên get_db ports .name), bus theo thứ tự bit
# clockwise: trái đặt từ dưới lên, trên từ trái sang, dưới từ phải sang -> đảo list trái và dưới (L-31)
edit_pin -pin [lreverse <a_data[0..63] a_valid a_bank a_ready>] -side Left -layer Metal3 -spread_type center \
    -spacing 7.0 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin <w_data[0..63] w_valid w_bank w_ready>  -side Top    -layer Metal4 -spread_type center \
    -spacing 7.0 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin [lreverse <c_data[0..255] c_valid c_ready>] -side Bottom -layer Metal4 -spread_type center \
    -spacing 1.8 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin <scan_en scan_in_* test_mode | APB nửa đầu | clk rst_n PCLK PRESETn | APB nửa sau, irq | scan_out_*> \
    -side Right -layer Metal3 -spread_type center \
    -spacing 4.4 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
check_floorplan -report_density -out_file reports/floorplan/check_floorplan.rpt
check_pin_assignment -out_file reports/floorplan/check_pin_assignment.rpt
write_io_file results/sa_pins.io
write_floorplan results/sa_02_floorplan.fp
write_db results/sa_02_floorplan.enc
```

Pitch pin tính từ kích thước core thật: dàn pin trên 80% chiều dài cạnh, snap theo bước 0.2 µm, tối thiểu 1.0 µm (giống v1).

### Kết quả (log `logs/02_floorplan.log1`, 53 s)

| Mục | Kết quả |
|---|---|
| Core | **590.60 × 589.95 µm**, aspect 1.0 |
| Die | **602.60 × 602.11 µm** (margin 6 µm cho ring) |
| Utilization | `Core Utilization = 59.994700`, `stdcell_area 611217 sites (209036 um^2) / alloc_area 1018785 sites (348424 um^2)` |
| Pin | trái 67, trên 67, dưới 258, phải 106 = 498. Pitch trái/trên/dưới/phải là 7.0 / 7.0 / 1.8 / 4.4 µm. `PORT_PLACE_STATUS = fixed`. |
| `check_pin_assignment` | `Total Pins : 498`, `Legally Assigned Pins : 498`, 0 illegal, 0 unplaced |
| `check_floorplan` | `No. of regular pre-routes not on tracks : 0`, Pin Density = 0.2028 |
| Warning | `IMPFP-325` (floorplan được resize theo `create_floorplan`), `IMPDBTCL-321` ×13 và `IMPCTE-107` (attribute sắp lỗi thời), `IMPFP-3961`, `TECHLIB-302`, `IMPLF-200`. Không có error. |
| File | `results/sa_02_floorplan.enc`, `sa_02_floorplan.fp`, `sa_pins.io` |

So với v1 3.6 ns: core 355.8 µm, die 367.8 × 364.4 µm. v2 lớn hơn khoảng 1.65 lần mỗi chiều.

Lần chạy lại sau L-31 (`logs/02_floorplan.log2`, 95 s): core, die, số pin và pitch giữ nguyên. Chỉ thứ tự bit trên cạnh trái và cạnh dưới thay đổi.

## S5b review: kiểm floorplan trước power grid

Mọi script chỉ đọc DB của stage 02 và ghi DB thử riêng (`results/trial_*.enc`). DB các stage không bị đụng tới.

### Lệnh, chép nguyên văn

Driver dùng chung (scratch `fprev.sh` / `fpopt.sh`), chạy trong `physical_design/v2_runs/p3p4_u60`:

```bash
export RUN_TAG=p3p4_u60 SYN_TAG=s4a_p3p4 CLK_PERIOD=3.4 UTIL=0.60 MMMC=multi
export SYN_RUN_DIR=$P/synthesis/v2_runs/s4a_p3p4 PD_RUN_DIR=$P/physical_design/v2_runs/p3p4_u60 SDC_DIR=$PD_RUN_DIR/constraints
$INNOVUS -stylus -no_gui -batch -files $P/physical_design/v2/scripts/<script>.tcl -log logs/<script> </dev/null
```

1. `fp_review.tcl`: pin, row, `place_design` thử (không tối ưu), eGR, timing.

```tcl
read_db results/sa_02_floorplan.enc ; apply_dont_use
foreach p [get_db ports] { ... [get_db $p .name] [get_db $p .layer.name] [get_db $p .location] }   ;# -> reports/fp_review/pins.txt
get_db rows ; get_db $rows .orient ; get_db $rows .site.name ; get_db $r .rect ; get_db current_design .core_bbox
read_def outputs/sa_top_v2.scandef        ;# bắt buộc trước place (IMPSP-9099)
place_design
check_place reports/fp_review/check_place.rpt
route_early_global
report_congestion -hotspot > reports/fp_review/congestion_hotspot.rpt
time_design -pre_cts -path_report -slack_report -num_paths 10 -report_dir reports/fp_review/timing -report_prefix sa_trial
report_timing_summary -checks {setup} -expand_views
report_timing -check_type recovery -max_paths 3 -view FUNC_SETUP_VIEW
report_timing -from [all_inputs]  -max_paths 3 -view FUNC_SETUP_VIEW
report_timing -to   [all_outputs] -max_paths 3 -view FUNC_SETUP_VIEW
write_db results/trial_place.enc
```

2. `fp_trial_opt.tcl`: `place_opt_design` thử. Đây là bằng chứng timing/congestion thật cho floorplan.

```tcl
read_db results/sa_02_floorplan.enc ; apply_dont_use
# dump pin -> reports/fp_review/opt/pins.txt (như trên)
read_def outputs/sa_top_v2.scandef
place_opt_design
check_place reports/fp_review/opt/check_place.rpt          ;# còn overlap (L-32)
place_detail
check_place reports/fp_review/opt/check_place_legal.rpt
time_design -pre_cts -path_report -slack_report -drv_report -num_paths 10 -report_dir reports/fp_review/opt/timing -report_prefix sa_trialopt
report_timing_summary -checks {setup} -expand_views ; report_timing -check_type recovery ... ; in2reg ; reg2out (như trên)
report_congestion -overflow    > reports/fp_review/opt/congestion_overflow.rpt
report_congestion -3d -hotspot > reports/fp_review/opt/congestion_3d.rpt
write_db results/trial_placeopt.enc
```

3. `fp_legal_chk.tcl`: tìm nguyên nhân overlap sau `place_opt_design` (L-32). Đọc `results/trial_placeopt.enc`, `check_place`, `place_detail`, `check_place`, `time_design -pre_cts -drv_report`.

4. Phân tích pin offline: `python3 pins_ana.py`. Script xếp từng pin vào cạnh gần nhất, kiểm nhóm/layer/pitch, kiểm bit 0 nằm ở đầu nào của bus, và vị trí clk/reset.

5. Ảnh: chạy `xvfb-run -a -s "-screen 0 1600x1200x24" $INNOVUS -stylus -files img2.tcl`, trong đó:

```tcl
read_db $::env(IDB) ; gui_fit ; gui_dump_picture $::env(IOUT) -format PNG -width 1400 -height 1400
```

Ra `reports/fp_review/floorplan.png` và `trial_placeopt.png`. Không có `-width/-height` thì ảnh chỉ 640×480. Trong Innovus 23.11 không có `gui_set_main_window_geometry` và `win_set_geometry`.

### Kết quả

| Kiểm | Kết quả |
|---|---|
| Row | 345 row, orient `mx`/`r0` xen kẽ, phủ hết core. Site `CoreSite` 0.2 × 1.71 µm |
| Well tap / endcap | LEF gsclib045 không có cell class WELLTAP/ENDCAP. v1 PVS DRC = 0 khi không có chúng, nên không chèn |
| Scan | `read_def`: 9 chain, 8756 bit |
| Pin (sau L-31) | trái 67 M3, trên 67 M4, dưới 258 M4, phải 106 M3, không sai nhóm. Pitch thật 7.03 / 7.4 / 2.0 / 4.56 µm. `a_data` bit 0 ở trên (y 532.86), `w_data` và `c_data` bit 0 ở bên trái (x 56.90 / 44.50), đơn điệu. clk/PCLK/rst_n/PRESETn ở 48.1–50.4% chiều cao cạnh phải |
| `place_design` thử (không opt) | Xoá 1068 buffer/inverter của Genus. WNS −20.762 ns, `max_tran` 1957 net, recovery −15.256 ns, in2reg −1.061 ns. Overflow 0% / 0% |

`place_opt_design` thử, so sánh thứ tự pin cũ và mới (pin mới = L-31). Timing đo sau `place_detail`:

| Mục | Pin cũ | Pin mới |
|---|---|---|
| WNS / TNS setup (FUNC, reg2reg) | −0.004 / −0.024 ns, 13 path | −0.007 / −0.050 ns, 16 path |
| in2reg / reg2out / in2out | +0.262 / +0.952 / +0.817 ns | +0.130 / +1.058 / +0.691 ns |
| ClockGate | +0.756 ns | +0.583 ns |
| Recovery (Async) | +1.553 ns | +1.272 ns |
| DRV real | 0 | 0 |
| eGR usage H / V | 5.0% / 6.7% (4.214e5 / 5.339e5 µm) | 4.8% / 6.6% (4.053e5 / 5.260e5 µm) |
| Overflow, hotspot 3D | 0 / 0 | 0 / 0 |
| Density | 47.26% | 47.13% |
| Instance | 56738 | 56638 |
| `check_place` sau `place_opt` / sau `place_detail` | 1354 / 0 | 1525 / 0 |
| Runtime | 576 s | 699 s |

Sau L-31, wirelength giảm 3.8% (H) và 1.5% (V). WNS chênh 3 ps, nằm trong mức nhiễu của optimizer. Recovery −4.572 ns lúc import đã hết: `place_opt_design` buffer cây reset.

## S5c: power grid (`03_power.tcl`)

### Lệnh, chép nguyên văn

Chạy: `RUN_TAG=p3p4_u60 bash physical_design/v2/run_pnr_v2.sh 03`

```tcl
read_db results/sa_02_floorplan.enc ; apply_dont_use
# 1. core ring: M11 trên/dưới, M10 trái/phải (giống v1)
set_db add_rings_target default ; set_db add_rings_extend_over_row 0 ; set_db add_rings_ignore_rows 0
set_db add_rings_avoid_short 0 ; set_db add_rings_skip_shared_inner_ring none
set_db add_rings_stacked_via_top_layer Metal11 ; set_db add_rings_stacked_via_bottom_layer Metal1
set_db add_rings_via_using_exact_crossover_size 1 ; set_db add_rings_orthogonal_only true
set_db add_rings_skip_via_on_pin { standardcell } ; set_db add_rings_skip_via_on_wire_shape { noshape }
add_rings -nets {VDD VSS} -type core_rings -follow core \
    -layer  {top Metal11 bottom Metal11 left Metal10 right Metal10} \
    -width  {top 2.0 bottom 2.0 left 2.0 right 2.0} \
    -spacing {top 0.5 bottom 0.5 left 0.5 right 0.5} \
    -offset {top 0.5 bottom 0.5 left 0.5 right 0.5} \
    -center 0 -threshold 0 -jog_distance 0 -snap_wire_center_to_grid none
check_drc -limit 10000 -out_file reports/power/drc_ring.rpt
# 2. stripe M10 dọc (giống v1)
set_db add_stripes_stacked_via_top_layer Metal11 ; set_db add_stripes_stacked_via_bottom_layer Metal1
add_stripes -nets {VDD VSS} -layer Metal10 -direction vertical \
    -width 1.0 -spacing 1.5 -set_to_set_distance 20 -start_from left -start_offset 5 -stop_offset 0 \
    -switch_layer_over_obs false -max_same_layer_jog_length 2 \
    -pad_core_ring_top_layer_limit Metal11 -pad_core_ring_bottom_layer_limit Metal1 \
    -block_ring_top_layer_limit Metal11 -block_ring_bottom_layer_limit Metal1 \
    -use_wire_group 0 -snap_wire_center_to_grid none
check_drc -limit 10000 -out_file reports/power/drc_m10.rpt
# 3. stripe M11 ngang (mới ở v2): via chỉ xuống tới M10
set_db add_stripes_stacked_via_top_layer Metal11 ; set_db add_stripes_stacked_via_bottom_layer Metal10
add_stripes -nets {VDD VSS} -layer Metal11 -direction horizontal \
    -width 1.0 -spacing 1.5 -set_to_set_distance 20 -start_from bottom -start_offset 5 -stop_offset 0 \
    -switch_layer_over_obs false -max_same_layer_jog_length 2 \
    -pad_core_ring_top_layer_limit Metal11 -pad_core_ring_bottom_layer_limit Metal10 \
    -block_ring_top_layer_limit Metal11 -block_ring_bottom_layer_limit Metal10 \
    -use_wire_group 0 -snap_wire_center_to_grid none
check_drc -limit 10000 -out_file reports/power/drc_m11.rpt
# 4. follow-pin M1 (giống v1)
set_db route_special_via_connect_to_shape { stripe }
route_special -connect {core_pin} -nets {VDD VSS} -layer_change_range {Metal1 Metal11} -core_pin_target {stripe} \
    -allow_jogging 1 -allow_layer_change 1 -crossover_via_layer_range {Metal1 Metal11} -target_via_layer_range {Metal1 Metal11}
check_drc -limit 10000 -out_file reports/power/drc_fp.rpt
# 5. kiểm
check_connectivity -type special -nets {VDD VSS} -check_pg_ports -out_file reports/power/pg_connectivity.rpt
check_floorplan -report_density -out_file reports/power/check_floorplan.rpt
check_pin_assignment -out_file reports/power/check_pin_assignment.rpt
write_db results/sa_03_power.enc
```

Sau mỗi bước, script đếm special wire và via theo layer: `get_db net:VDD .special_wires`, `.layer.name`, `.special_vias`. Kết luận DRC lấy từ chính file report (xem ghi chú bên dưới). Ảnh: `fp_image.tcl` với `IDB=results/sa_03_power.enc`, ra `reports/power/power.png` (bản sao ở `docs/img/v2_power.png`).

### Kết quả (log `logs/03_power.log1`, 48 s)

| Bước | Wire mỗi net (VDD = VSS) | Via mỗi net | `check_drc` |
|---|---|---|---|
| Ring | 4 (M10 2, M11 2) | 4 | No DRC violations were found |
| + stripe M10 | 34 (M10 32 = 30 stripe + 2 cạnh ring) | 64 | No DRC violations were found |
| + stripe M11 | 64 (M11 32) | 1024 | No DRC violations were found |
| + follow-pin | 237 (M1 173) | 47734 | No DRC violations were found |

- Ring chiếm 2 × 2.0 + 0.5 + 0.5 = 5.0 µm, trong margin 6.0 µm. Khe giữa hai ring 0.5 µm thỏa SPACINGTABLE của M10/M11 (rộng 1.5–2.5 µm thì cần tối đa 0.45 µm).
- 345 row cho 346 rail M1, VDD và VSS mỗi net 173 rail.
- `check_connectivity`: `692 Problem(s) (IMPVFC-94): The net has dangling wire(s)`. Cả 692 đều là đầu rail M1 ở mép core (x = 6.000 và 596.600), tức 346 rail × 2 đầu. Không có lỗi open hay short. v1 cùng bước này có 406 dangling, và về 0 ở stage 07 (`Found no problems or warnings`) khi cell và filler đã lấp các hàng. Sẽ kiểm lại ở stage 07 v2.
- `IMPVFC-96` (20 lần hiện, phần còn lại bị chặn bởi `EMS-27`): pin D/RN được nối thẳng vào VDD, ví dụ `u_rst_apb/rst_ff1_reg` D và RN của `p_q_reg`. Đây là hằng số từ netlist Genus. Stage 04 sẽ thay bằng TIEHI/TIELO bằng `add_tieoffs`, giống v1.
- `check_floorplan`: `No. of regular pre-routes not on tracks : 0`, core utilization 59.99%. `check_pin_assignment`: 498/498 hợp lệ.
- Lần chạy đầu (`03_power.log`, 89 s) cho cùng wire, via và report DRC. Nhưng helper đếm `get_db markers` nên in ra `PG_DRC_fp = 692 markers`: số này gộp cả marker dangling của connectivity, không phải DRC. Đã đổi helper sang đọc kết luận trong file `drc_*.rpt`. Câu `get_db attributes add_stripes_*` (in danh sách attribute) trả về rỗng và đã bị bỏ; mọi `set_db add_rings_*` và `add_stripes_*` đều được nhận, không có error.

## S5d: placement (`04_place.tcl`)

Kế hoạch đã chốt ngày 2026-12-24, đối chiếu skill innovus-block (ch06, ch07, ch09, ch10) với v1 `04_place`. Early clock flow chưa bật ở stage này mà để sang S5e cùng CTS spec.

### Lệnh, chép nguyên văn

Chạy: `RUN_TAG=p3p4_u60 bash physical_design/v2/run_pnr_v2.sh 04`. Trước đó đã kiểm cú pháp bằng `help` trong một session riêng (`logs/help04.tcl`). Kết quả: `report_scan_chains` không có trong 23.11 (`No help entry`); các lệnh dưới đây đều có.

```tcl
read_db results/sa_03_power.enc ; apply_dont_use
read_def outputs/sa_top_v2.scandef
trace_scan -verbose true
create_basic_path_groups -expanded
report_path_groups > reports/place/path_groups.rpt
set_path_group_options reg2reg   -effort_level high -weight 2
set_path_group_options reg2cgate -weight 1
source physical_design/v2/scripts/rc_factors_pre_route.tcl   ;# update_rc_corner -pre_route_cap/-pre_route_res
place_opt_design -report_dir reports/place/place_opt -report_prefix sa_place_opt
check_place reports/place/check_place_after_placeopt.rpt
add_tieoffs -lib_cell {TIEHI TIELO}
place_detail
check_place reports/place/check_place.rpt            ;# cổng: lỗi nếu còn vi phạm (L-32)
write_db results/sa_04_place.enc                     ;# ghi DB trước các report (L-33)
trace_scan -verbose false
write_def_by_section reports/place/scan_reordered.def -scan_chains -no_nets -no_comp
report_rc_factors -pre_route true -reference high -out_file reports/place/rc_factors_check.tcl
report_congestion -overflow    > reports/place/congestion_overflow.rpt
report_congestion -3d -hotspot > reports/place/congestion_3d.rpt
report_density_map -grid_length 10 -threshold 0.75 > reports/place/density_map.rpt
check_floorplan -report_density -out_file reports/place/check_floorplan.rpt
time_design -pre_cts -expanded_views -path_report -slack_report -drv_report -num_paths 10 -report_dir reports/place/timing -report_prefix sa_place
time_design -pre_cts -hold -expanded_views -report_dir reports/place/timing -report_prefix sa_place
report_timing_summary -checks {setup} -expand_views > reports/place/timing_summary.rpt
report_timing -check_type recovery -max_paths 3 > reports/place/recovery.rpt
report_timing -from [all_inputs] -max_paths 3 ; report_timing -to [all_outputs] -max_paths 3
```

### Hệ số RC (innovus-block ch09)

Lần chạy 1 (`logs/04_place_run1.log`, report ở `reports/place_run1/`) dùng hệ số mặc định 1.0. `report_rc_factors -pre_route true -reference high` so với IQuantus effort high và đề nghị như sau:

| RC corner | pre_route_cap | pre_route_res |
|---|---|---|
| RC_WORST_125 | 1.140 | 1.016 |
| RC_WORST_0 | 1.140 | 1.021 |
| RC_BEST_125 | 1.133 | 1.011 |
| RC_BEST_0 | 1.133 | 1.015 |

Cap lệch khoảng 14%, nằm ngoài khoảng 0.9–1.1 mà khoá học coi là ổn, nhưng vẫn trong ±20%. Người dùng đồng ý áp hệ số trước `place_opt_design` (file `physical_design/v2/scripts/rc_factors_pre_route.tcl`). Trong log lần 2, `RC_FACTOR` xác nhận cả 4 corner đã nhận giá trị. Lần kiểm lại sau place đề nghị 1.139/1.133 (cap) và 1.014–1.023 (res), gần như trùng với giá trị đang dùng.

### Kết quả (lần 2, `logs/04_place.log1`, 891 s)

| Mục | Lần 1 (hệ số 1.0) | Lần 2 (hệ số RC) |
|---|---|---|
| Setup FUNC WNS / TNS | −0.014 / −0.031 ns, 8 path reg2reg | **−0.005 / −0.013 ns, 7 path reg2reg** |
| in2reg / reg2out / in2out / reg2cgate | +0.233 / +0.828 / +0.808 / +0.822 ns | +0.025 / +1.082 / +0.760 / +0.817 ns |
| SCAN_SETUP_VIEW | +43.917 ns | +43.715 ns |
| Hold, thấp nhất trên mọi view | +0.012 ns | +0.014 ns (FUNC_HOLD +0.015, SCAN_HOLD +0.014) |
| Recovery | +1.712 ns | +1.336 ns |
| DRV (real) | 0 | 0 |
| `check_place` sau `place_opt` / sau `place_detail` | 1447 / 0 | 1864 / 0 |
| Tie cell | 33 | 33 |
| Instance | không ghi DB | 57272 |
| eGR usage H / V, overflow, hotspot 3D | 5.1% / 7.1%, 0, 0 | 5.1% / 7.1% (4.057e5 / 5.401e5 µm), 0, 0 |
| Bin density > 0.75 (bin 86 site × 10 row) | 5.55% (68/1225) | 7.51% (92/1225), tối đa (0.80–0.85] 2 bin |

- Scan: `trace_scan` báo `Successfully traced 9 scan chains (total 8756 scan bits)` và `9 scan chains passed sanity check`. Reorder chạy trong `place_opt_design` (`Begin: Reorder Scan Chains`). `get_db scan_chains` trả về 0 nên không dùng để đếm. Chain sau reorder ở `reports/place/scan_reordered.def`.
- Warning: `IMPEXT-1392` (19 lần hiện) xuất phát từ bước extraction IQuantus của `report_rc_factors` trên dây eGR (`No physical connectivity found between terminal wire segment`). eGR không DRC/LVS clean (ch07) nên đây là điều dự kiến. `IMPOPT-7330`: fanout của `scan_en` và `rst_core_n` vượt `delaycal_use_default_delay_limit 1000`.
- WNS −5 ps ở 7 path reg2reg là pre-CTS với clock ý tưởng. Sẽ xử lý ở CTS (useful skew) và `opt_design -post_cts`.
- Ảnh: `reports/place/place.png`, bản sao ở `docs/img/v2_place.png`.

## Multi-Vt: chạy lại 01→04 thành run `p3p4_u60_mvt` (D10). Lần 1 bị L-36, nay là `p3p4_u60_mvt_l36`

> **Lưu ý (L-36):** mọi số trong mục này và mục S5e (bảng A/B, vòng hold) đo trên run lần 1, khi input mất `set_driving_cell` từ stage 02 trở đi. Số liệu đúng nằm ở mục "Multi-Vt lần 2 + S5f route" bên dưới. Log của lần 1 nằm trong `physical_design/v2_runs/p3p4_u60_mvt_l36/`.

Khi chuẩn bị CTS, đọc lại các quyết định thì thấy MMMC chỉ nạp thư viện SVT, trong khi D10 chốt SVT + LVT + HVT. Ngày 2026-12-24 người dùng chọn "multi-Vt đầy đủ". Run SVT `p3p4_u60` được giữ nguyên để so sánh.

- Thư viện: `gsclib045_lvt` và `gsclib045_hvt`, mỗi bộ 487 cell. Tên cell có hậu tố riêng (`CLKBUFX8LVT`, `CLKBUFX8HVT`), dùng chung `SITE CoreSite`, có đủ LEF, lib, GDS, CDL và Verilog. Cả 3 file `.lib` đều khai báo `library (slow_vdd1v0)`, nhưng Innovus vẫn nạp chung được, 0 error.
- Script:
  - `run_pnr_v2.sh` thêm `VT=svt|multi` (mặc định `svt`).
  - `mmmc.tcl` thêm 2 lib vào `LIB_SLOW`/`LIB_FAST` khi `VT=multi` (dòng `MMMC_LIBS` trong log).
  - `01_init.tcl` thêm 2 LEF macro (dòng `LEFS`).
  - `common.tcl`: `apply_dont_use` áp cho `OAI32X1`, `OAI32X1LVT` và `OAI32X1HVT`.
- Chạy: `RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 01 02 03 04`. Dùng cùng script và cùng hệ số RC với run SVT.

| Mục (stage 04) | SVT `p3p4_u60` | Multi-Vt `p3p4_u60_mvt` |
|---|---|---|
| Setup FUNC WNS / TNS | −0.005 / −0.013 ns | **+0.003 / 0** |
| in2reg | +0.025 ns | +0.714 ns |
| Hold thấp nhất | +0.014 ns | −0.002 ns (TNS −0.006) |
| Recovery | +1.336 ns | +1.955 ns |
| `check_place` sau place_opt / cuối | 1864 / 0 | 734 / 0 |
| Instance | 57272 | 56804 |
| eGR usage H / V, overflow | 5.1% / 7.1%, 0 | 5.0% / 7.0%, 0 |
| `report_rc_factors` kiểm lại | cap 1.139/1.133 | cap 1.140/1.133, res 1.015–1.024 |

Stage 03 multi-Vt: `PG_DRC_*` = clean ở cả 4 bước. Runtime các stage: 01 89 s, 02 63 s, 03 62 s, 04 861 s.

## S5e: CTS (`05_cts.tcl`, `05h_hold.tcl`)

Kế hoạch đã chốt ngày 2026-12-24, đối chiếu skill `cts` (RAK CCOpt) và `innovus-block` ch11:

- So sánh 2 cấu hình: A là CCOpt mặc định, B là hybrid flexible H-tree + CCOpt.
- Từ stage này trở đi: `design_flow_effort extreme` và `opt_skew_ccopt extreme` (D11).
- Clock cell dùng LVT.
- Chọn A, rồi chạy thêm một vòng hold.

### Lệnh, chép nguyên văn

Trước khi viết script đã kiểm cú pháp bằng `help` (`logs/help05.tcl`). Các lệnh và attribute dưới đây đều có trong 23.11.

```tcl
read_db results/sa_04_place.enc ; apply_dont_use
set_db design_flow_effort extreme ; set_db opt_skew_ccopt extreme
create_route_rule -name CTS_2W2S -width_multiplier {Metal5:Metal8 2} -spacing_multiplier {Metal5:Metal8 2}
create_route_type -name cts_trunk -route_rule CTS_2W2S -top_preferred_layer Metal8 -bottom_preferred_layer Metal7 -preferred_routing_layer_effort high
create_route_type -name cts_leaf -top_preferred_layer Metal6 -bottom_preferred_layer Metal5 -preferred_routing_layer_effort high
set_db cts_route_type_trunk cts_trunk ; set_db cts_route_type_top cts_trunk ; set_db cts_route_type_leaf cts_leaf
set_db cts_buffer_cells       {CLKBUFX2LVT CLKBUFX3LVT CLKBUFX4LVT CLKBUFX6LVT CLKBUFX8LVT CLKBUFX12LVT CLKBUFX16LVT CLKBUFX20LVT}
set_db cts_inverter_cells     {CLKINVX1LVT CLKINVX2LVT CLKINVX3LVT CLKINVX4LVT CLKINVX6LVT CLKINVX8LVT CLKINVX12LVT CLKINVX16LVT CLKINVX20LVT}
set_db cts_clock_gating_cells {TLATNTSCAX2LVT TLATNTSCAX3LVT TLATNTSCAX4LVT TLATNTSCAX6LVT TLATNTSCAX8LVT TLATNTSCAX12LVT TLATNTSCAX16LVT TLATNTSCAX20LVT}
set_db cts_target_max_transition_time 0.15
check_design -type cts -out_file reports/cts_<CFG>/check_design_cts.rpt
create_clock_tree_spec -out_file reports/cts_<CFG>/clock_tree.spec
source reports/cts_<CFG>/clock_tree.spec                 ;# L-34
# chỉ có ở B:
create_flexible_htree -name htree_clk -source [get_db ports clk] -sink_grid {4 4} \
    -sink_grid_box {6.0 6.08 596.6 596.03} -sink_grid_sink_area {40 40} -sink_instance_prefix HTREE_TAP \
    -trunk_cell CLKBUFX20LVT -final_cell CLKBUFX16LVT -image_directory reports/cts_B/htree_pics
synthesize_flexible_htrees
# cả hai cấu hình:
clock_opt_design -check_cts_config
clock_opt_design -report_dir reports/cts_<CFG>/clock_opt -report_prefix sa_cts
opt_design -post_cts -hold -report_dir reports/cts_<CFG>/opt_hold -report_prefix sa_cts_hold
write_db results/sa_05_cts_<CFG>.enc
report_clock_trees -summary -out_file ... ; report_clock_trees -out_file ... ; report_skew_groups -out_file ...
check_place ... ; time_design -post_cts -expanded_views ... ; time_design -post_cts -hold -expanded_views ...
set_db timing_enable_simultaneous_setup_hold_mode true ; report_timing -check_type removal -max_paths 3   ;# L-34
```

Lệnh chạy: `CTS_CFG=A|B RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 05`.

Power so sánh (`cts_power.tcl`): `read_db results/sa_05_cts_<CFG>.enc`, `report_power -out_file`, `report_power -clock_network all -out_file`. Đây là power vectorless, đơn vị `Power Units = 1mW`.

Vòng hold (`05h_hold.tcl`, chạy bằng `CTS_PICK=A ... run_pnr_v2.sh 05h`):

```tcl
read_db results/sa_05_cts_A.enc ; apply_dont_use
set_db design_flow_effort extreme ; set_db opt_hold_target_slack 0.03
opt_design -post_cts -hold -report_dir reports/cts_hold/opt_hold -report_prefix sa_hold
check_place reports/cts_hold/check_place.rpt          ;# cổng: lỗi nếu còn vi phạm
write_db results/sa_05_cts.enc
time_design -post_cts / -post_cts -hold (-expanded_views), removal ở simultaneous mode
```

### Spec

`create_clock_tree_spec` tạo 2 clock tree (`clk`, `pclk`) và 4 skew group:

- `clk/FUNC_MODE`: 8139 sink.
- `pclk/FUNC_MODE`: 617 sink.
- `sclk/SCAN_MODE` và `spclk/SCAN_MODE`: dùng cùng port với hai skew group trên.

### Kết quả A và B (`logs/05_cts.log2` cho A, `logs/05_cts.log3` cho B)

| Mục | A: CCOpt mặc định | B: flexible H-tree 4×4 + CCOpt |
|---|---|---|
| Setup FUNC WNS / TNS | −0.001 / −0.001 ns (1 path) | +0.002 / 0 |
| Hold WNS / TNS, mọi view | −0.001 / −0.019 ns (36 path) | −0.001 / −0.007 ns (23 path) |
| FUNC_HOLD_SS_RCB | +0.164 ns | +0.140 ns |
| Recovery / removal | +1.859 / +0.004 ns | +1.637 / +0.007 ns |
| Insertion clk, DC_SS_RCW setup.late (min/max/avg) | 0.420 / 0.580 / 0.520 ns | 0.456 / 0.685 / 0.588 ns |
| Skew clk (target tự tính *0.096 ns, chưa đạt) | 0.160 ns | 0.228 ns |
| Insertion / skew pclk | 0.362–0.476 / 0.114 ns | 0.406–0.529 / 0.124 ns |
| Skew clk, DC_FF_RCB hold.early | 0.043 ns | 0.063 ns |
| Buffer clock / ICG / tổng cell clock | 56 / 169 / 225 | 73 / 198 / 271 |
| Diện tích / cap clock | 1407.672 µm² / 0.098 pF | 1611.162 µm² / 0.093 pF |
| Transition (target 0.15) | trunk max 0.154 (1 net vượt), leaf max 0.149 | top 0.068, trunk 0.147, leaf max 0.151 |
| Clock power `clk` + `pclk` | **0.743 mW** (0.729 + 0.015) | 0.899 mW (0.885 + 0.014) |
| Total power (vectorless) | 12.42 mW | 12.62 mW |
| Tỉ lệ Vt SVT / LVT / HVT | 29117 / 26940 / 557 | 29181 / 27042 / 484 |
| Instance / runtime | 56614 / 760 s | 56707 / 744 s |

- Người dùng chọn **A**:
  - Clock power thấp hơn 17%; insertion, skew, số buffer và diện tích đều nhỏ hơn.
  - B chỉ hơn khoảng 3 ps setup và 12 ps hold TNS.
- Với block 600 µm, H-tree không mang lại lợi ích về OCV. Ở B, CTS clone thêm 29 ICG.

### Sau vòng hold (`logs/05h_hold.log`, 350 s)

| Mục | Kết quả |
|---|---|
| Setup FUNC WNS / TNS | **0.000 / 0**, 0 path vi phạm (in2reg +0.414, reg2out +1.245, reg2cgate +1.114 ns) |
| Hold WNS / TNS, mọi view | **+0.028 ns / 0**, 0 path vi phạm (target 0.03) |
| Removal | +0.032 ns (`u_csr/irq_reg/RN`) |
| DRV | 0 |
| `check_place` | 0 |
| Instance | 58334 (thêm 1720 so với A) |

DB đi tiếp: `results/sa_05_cts.enc`.

## Multi-Vt lần 2 + S5f route (run `p3p4_u60_mvt`, sau L-35/L-36)

### Lệnh, chép nguyên văn

Chạy cả chuỗi:

```bash
CTS_CFG=A CTS_PICK=A RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh <01|02|03|04|05|05h|06>
```

Khi `VT=multi`, stage 01 gọi `bash physical_design/v2/make_mvt_libs.sh`. Script này dùng `sed "s/^library (slow_vdd1v0) {/library (slow_vdd1v0_lvt) {/"` (tương tự cho fast và hvt) để ghi ra `physical_design/v2_libs/`, rồi kiểm `diff` chỉ có 2 dòng khác nhau.

Trước khi viết `06_route.tcl` đã kiểm cú pháp bằng `help` (`logs/help06.tcl`):

- Stylus 23.11 **không có** `route_global` (`No help entry`).
- Có `route_global_detail`, `route_detail` và `route_design -clock_eco`.
- Lệnh legacy `globalRoute` dùng được qua `eval_legacy`.
- `check_drc -ignore_trial_route` có; `route_eco -fix_drc` tương đương `ecoRoute -fix_drc`.

```tcl
read_db results/sa_05_cts.enc ; apply_dont_use
set_db design_flow_effort extreme
set_db route_design_with_timing_driven true ; set_db route_design_with_si_driven true
set_db route_detail_use_multi_cut_via_effort medium ; set_db route_detail_fix_antenna true
set_db route_design_antenna_diode_insertion true ; set_db route_design_antenna_cell_name ANTENNA
set_db opt_hold_target_slack 0.03
# 06a0 clock nets (L-35)
check_drc -ignore_trial_route -limit 100000 -out_file reports/route/06a0/drc_clock_before.rpt
route_design -clock_eco
check_drc -ignore_trial_route -limit 100000 -out_file reports/route/06a0/drc_clock_after.rpt   ;# cổng = 0
# 06a global
eval_legacy {globalRoute}
report_congestion -overflow ; report_congestion -3d -hotspot ; write_db results/sa_06a_groute.enc
# 06b detail
route_detail ; write_db results/sa_06b_droute.enc
check_drc -limit 100000 ; check_connectivity -type regular ; check_antenna ; report_route -summary ; report_route -multi_cut
set_db extract_rc_engine post_route
time_design -post_route -expanded_views ... ; time_design -post_route -hold -expanded_views ...
# 06c opt
opt_design -post_route -setup -hold -report_dir reports/route/06c/opt -report_prefix sa_route_opt
route_eco -fix_drc
check_place ; write_db results/sa_06_route.enc
(lặp lại các check ở 06b) ; report_timing -check_type recovery
set_db timing_enable_simultaneous_setup_hold_mode true ; report_timing -check_type removal
# cổng: drc = 0, open (IMPVFC-92/96) = 0, antenna = 0
```

### Kết quả các stage (lần 2)

| Stage | Kết quả |
|---|---|
| 01 / 02 / 03 | 100 s / 50 s / 46 s. Không có `**WARN: (IMPCTE-285)` |
| 04 place (652 s) | Setup WNS +0.038 ns / TNS 0. Hold −0.002 / −0.009 ns. `check_place` 812, về 0 sau `place_detail`. 56877 inst |
| 05 CTS A (713 s) | Setup 0.000 / 0. Hold −0.002 / −0.007 ns (16 path). Skew clk 0.234 ns, insertion 0.424–0.658 ns. pclk: skew 0.129 ns, insertion 0.407–0.536 ns. 60 buffer + 169 ICG, 1409.724 µm². Vt SVT/LVT/HVT 29335/27007/318. 56660 inst |
| 05h hold (268 s) | Setup +0.001 ns / 0. Hold **+0.029 ns**, 0 path vi phạm. `check_place` 0. 57946 inst |

### S5f route (`logs/06_route.log`, 788 s)

| Pha | Kết quả |
|---|---|
| 06a0 clock ECO | `CLOCK_DRC_BEFORE = 1113`, `CLOCK_DRC_AFTER = 0` |
| 06a global | `Overflow after GR: 0.00% H + 0.00% V`. eGR usage 5.3% H / 7.3% V (4.245e5 / 5.539e5 µm). Hotspot max 0.44, total 10.22 (Metal1) |
| 06b detail | DRC 1, connectivity sạch, antenna 6 vi phạm / 2 net. Wire 849793.660 µm. Setup +0.062 ns, hold +0.019 ns, max_tran 20 net (86 term, worst −0.043 ns) |
| 06c opt + `route_eco -fix_drc` | **DRC 0** (`No DRC violations were found`), **connectivity sạch**, antenna 6 vi phạm / 2 net. Wire 861047.750 µm. Setup **+0.039 ns** / TNS 0 (in2reg +0.473, reg2out +0.971, reg2cgate +0.998 ns). Hold **+0.028 ns** / 0. max_tran 1 net (4 term, −0.002 ns). Recovery +1.416 ns, removal +0.035 ns. 58487 inst |
| Multi-cut via (06c) | Via1 71.8%, Via2 84.8%, Via3 84.4% |

Cổng cuối báo `ROUTE_GATE drc=0 opens=0 antenna=6`, nên stage bị đánh fail. DB `results/sa_06_route.enc` đã được ghi trước cổng.

### Antenna còn lại sau lần chạy đầu của 06 (`logs/06_route.log`), dẫn tới L-37

- Net `CTS_8` (pin `CTS_idc_buf_00093/A`, CLKBUFX2LVT) và `u_core/CTS_20` (pin CK của 5 ICG TLATNTSCAX2/X3LVT). Vi phạm PAR ở Metal7: tỉ lệ 718–1131, giới hạn `ANTENNAAREARATIO 475`.
- `route_design_antenna_diode_insertion` báo `0 diode(s) added`. LEF Metal7 chỉ có `ANTENNAAREARATIO` (PAR) và `ANTENNACUMDIFFAREARATIO` (cumulative). Diode `ANTENNA` (`ANTENNADIFFAREA 0.3439`) chỉ giúp được rule cumulative.
- Mọi cỡ TLATNTSCA (X2 đến X20 LVT) đều có `ANTENNAGATEAREA 0.0162` ở CK, nên tăng kích thước cell không giúp.
- Thử `ant_probe.tcl` trên `sa_06_route.enc`: `delete_routes -net {CTS_8 u_core/CTS_20}`, rồi `route_eco`, rồi `check_antenna`, lặp 3 vòng. Kết quả lần lượt 6 → 2 → 2 → 2 vi phạm (còn `u_core/CTS_20`), DRC vẫn 0, connectivity sạch.

### ECO antenna (`ant_fix.tcl`, L-37) và kết quả cuối của 06 (`logs/06_route.log1`, 1248 s)

`06_route.tcl` gọi `ant_fix.tcl` ngay sau `route_eco -fix_drc`:

```tcl
check_antenna -out_file reports/route/antenna_eco/antenna_0.rpt
delete_routes -net <các net trong antenna_0.rpt> ; route_eco
check_antenna -out_file reports/route/antenna_eco/antenna_1.rpt
# với mỗi "PIN: <inst> (<cell>) <term>" còn trong antenna_1.rpt:
eco_add_repeater -pins <inst>/<term> -cells CLKBUFX4LVT -location <pin .location> -name ANT_ECO_BUF_<k>
route_eco
check_antenna -out_file reports/route/antenna_eco/antenna_2.rpt
opt_design -post_route -drv  -report_dir reports/route/antenna_eco/opt_drv  -report_prefix sa_drv
opt_design -post_route -hold -report_dir reports/route/antenna_eco/opt_hold -report_prefix sa_hold
route_eco -fix_drc
```

Probe trên DB trước khi đưa vào script: `ant_probe.tcl`, log `logs/ant_probe*.log*`, report `reports/route/probe*`.

| Mục (06c cuối) | Kết quả |
|---|---|
| Antenna | 6, sau route lại còn 2, sau 2 buffer còn **0** |
| DRC / connectivity | **No DRC violations were found** / **Found no problems or warnings.** |
| Setup FUNC WNS / TNS | **+0.046 ns / 0** (in2reg +0.473, reg2out +0.971, reg2cgate +0.998, in2out +0.930 ns) |
| Hold WNS / TNS, mọi view | **+0.029 ns / 0** |
| DRV | max_cap 0, max_tran 0 |
| Recovery / removal | +1.356 / +0.029 ns |
| Instance / wire | 58618 / 861606.695 µm |

Run dir report của lần chạy đầu: `reports/route_run1/`. DB cuối: `results/sa_06_route.enc`.

## S5g: finish (`07_finish.tcl`, `logs/07_finish.log`, 344 s)

Chạy: `RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 07`. Trước đó đã kiểm `help` (`logs/help06.tcl`): `add_fillers`, `check_filler`, `check_metal_density`, `write_stream`, `write_netlist`, `write_sdf`, `write_parasitics` và `report_power` đều có; `check_process_antenna` (v1 dùng) **không có**, nên thay bằng `check_antenna`.

### Lệnh, chép nguyên văn

```tcl
read_db results/sa_06_route.enc ; apply_dont_use
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
check_filler -out_file reports/finish/check_filler.rpt
check_drc -limit 100000 -out_file reports/finish/drc.rpt
check_connectivity -type regular -out_file reports/finish/connectivity.rpt
check_connectivity -type special -nets {VDD VSS} -check_pg_ports -out_file reports/finish/pg_connectivity.rpt
check_antenna -out_file reports/finish/antenna.rpt
check_place reports/finish/check_place.rpt
check_metal_density -report reports/finish/metal_density.rpt
report_route -summary ; report_clock_trees -summary -out_file ... ; report_skew_groups -out_file ...
write_db results/sa_07_final.enc
eval_legacy "saveNetlist results/sa_top_postroute.v"
eval_legacy "saveNetlist -phys -includePowerGround results/sa_top_postroute_pg.v"
write_sdf results/sa_top_postroute_<slow|fast>.sdf -max_view <V> -min_view <V> -typical_view <V> \
    -target_application verilog -interconnect all -recompute_delay_calc     ;# V = FUNC_SETUP_VIEW / FUNC_HOLD_VIEW
write_parasitics -spef_file results/sa_top_postroute.spef
write_stream results/sa_top_final.gds -map_file physical_design/config/streamOut_gpdk045_assura_lvs.map \
    -merge {gsclib045.gds gsclib045_lvt.gds gsclib045_hvt.gds} -mode all -unit 2000 -structure_name sa_top \
    -report_file reports/finish/streamout.rpt
time_design -post_route -expanded_views ... ; time_design -post_route -hold -expanded_views ...
report_power -view FUNC_SETUP_VIEW -out_file ... ; report_power -view FUNC_SETUP_VIEW -clock_network all -out_file ...
set_db timing_enable_simultaneous_setup_hold_mode true
report_timing_summary -checks {setup hold drv clock} -expand_views ; report_timing -check_type recovery|removal
# cổng: DRC 0, connectivity và PG "Found no problems or warnings", antenna 0, OAI32X1* = 0
```

### Kết quả

| Mục | Kết quả |
|---|---|
| Cổng | `FINISH_GATE drc=0 conn_problems=0 pg_problems=0 antenna=0 oai32x1=0` |
| Filler | 75429 instance |
| Std cell (không tính filler) | 58618, diện tích 162436.662 µm² |
| Tỉ lệ Vt SVT / LVT / HVT | 23400 / 27707 / 7511 (sau CTS là 29335 / 27007 / 318, nên opt post-route đã đổi khoảng 7200 cell sang HVT) |
| Die | 602.6 × 602.11 µm |
| Setup FUNC WNS / TNS | **+0.046 ns / 0** |
| Hold WNS, mọi view | **+0.029 ns** |
| DRV | 0 |
| Recovery / removal | +1.356 / +0.029 ns |
| Clock | clk: skew 0.291 ns, insertion 0.417–0.707 ns. pclk: skew 0.136 ns. 62 buffer + 169 ICG (1414.854 µm²) |
| Power FUNC_SETUP_VIEW (vectorless) | Tổng 11.829 mW: internal 6.980, switching 4.841, leakage 0.0085 mW. Clock 0.722 mW (clk 0.708, pclk 0.014) |
| Metal density | `A total of 1055 density violation(s)`, `Windows < Min. Density = 1055`, `> Max = 0` (chưa có metal fill) |
| GDS | `sa_top_final.gds` 53 MB. 22 dòng `IMPOGDS-4003 Ignoring duplicate structure <cell>LVT` trong logv |
| File xuất | `sa_top_postroute.v`, `sa_top_postroute_pg.v`, `sa_top_postroute_slow.sdf`, `sa_top_postroute_fast.sdf`, `sa_top_postroute.spef` |

Warning khác: `IMPSP-5217` (add filler trên DB đã route; v1 cùng tình trạng, DRC sau filler vẫn 0), `IMPSP-9057` (filler FIXED), `IMPTCM-77` (option NanoRoute đã lỗi thời).

## S5h: sửa theo PVS DRC (L-38, L-39); bản cuối của `p3p4_u60_mvt`

PVS DRC tìm ra rule stack via `VIAk.X.3_VIAk.X.4`, rule mà Innovus `check_drc` không kiểm (chi tiết ở `docs/tools/pvs.md` và PNR_LOG L-38).

Thay đổi trong `05_cts.tcl` (chạy lại 05 → 05h → 06 → 07):

```tcl
create_route_rule -name CTS_2W2S -width_multiplier {Metal4:Metal5 2} -spacing_multiplier {Metal4:Metal5 2} -min_cut {Via1:Via4 2}
create_route_rule -name CTS_LEAF_2CUT -min_cut {Via1:Via3 2}
create_route_type -name cts_trunk -route_rule CTS_2W2S -prefer_multi_cut_via -top_preferred_layer Metal5 -bottom_preferred_layer Metal4 -preferred_routing_layer_effort high
create_route_type -name cts_leaf  -route_rule CTS_LEAF_2CUT -prefer_multi_cut_via -top_preferred_layer Metal4 -bottom_preferred_layer Metal3 -preferred_routing_layer_effort high
set_db route_detail_use_multi_cut_via_effort high
```

Trong `06_route.tcl`: multi-cut effort `high`, và lặp `check_drc` → `route_eco -fix_drc` tối đa 3 vòng (L-39).

Stage mới `06v_viafix.tcl` (`CTS_CFG=A CTS_PICK=A RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 06v 07`):

```tcl
read_db results/sa_06_route.enc
# điểm lỗi: pvs/drc_prefill/viastack_pts.txt; chọn net có via phủ >= 5 tầng cut tại điểm đó (.via_def.name M<a>_M<b>)
set_route_attributes -nets <n> -top_preferred_routing_layer 5 -preferred_routing_layer_effort hard
delete_routes -net <nets> ; route_eco
set_db opt_hold_target_slack 0.03 ; opt_design -post_route -drv
check_drc -> route_eco -fix_drc (tối đa 3 vòng) ; check_drc ; check_connectivity -type regular ; check_antenna ; check_place
write_db results/sa_06_route.enc ; time_design -post_route [-hold] -expanded_views
# cổng: drc 0, connectivity sạch, antenna 0
```

Kết quả từng bước:

| Bước | Log | Kết quả |
|---|---|---|
| 05 CTS (clock M3–M5) | `05_cts.log2`, 731 s | 56762 inst. Vt 29105 / 27140 / 517 |
| 05h hold | `05h_hold.log2`, 283 s | 58314 inst |
| 06 route | `06_route.log5`, 1405 s | `CLOCK_DRC_BEFORE = 836` → 0. `ANT_ECO_0 = 0`. `DRC_ECO_PASS 2 before = 0`. Cổng: drc 0, opens 0, antenna 0 |
| 06v vòng 1 | `06v_viafix.log`, 161 s | 36 điểm, 31 net giới hạn tối đa M5. Cổng 0/0/0. Sau đó 07: max_tran 7 net (93 term, −0.075 ns) → thêm `-drv` |
| 06v vòng 2 | `06v_viafix.log1`, 247 s | 0 điểm, opt DRV. Cổng 0/0/0 |
| 07 finish | `07_finish.log4`, 328 s | `FINISH_GATE drc=0 conn_problems=0 pg_problems=0 antenna=0 oai32x1=0` |

Bản cuối (`reports/finish`):

| Mục | Kết quả |
|---|---|
| Setup FUNC WNS / TNS | **+0.015 ns / 0** |
| Hold WNS, mọi view | **+0.007 ns** (dưới target 0.03 nhưng dương) |
| DRV | 0 |
| Recovery / removal | +1.652 / +0.031 ns |
| Clock clk | Insertion 0.366–0.534 ns, skew 0.169 ns; pclk skew 0.181 ns; 60 buffer + 169 ICG |
| Power (vectorless) | 12.015 mW, trong đó clock 0.828 mW |
| Std cell / filler | 59094 (163483.524 µm²) / 75746. Vt SVT/LVT/HVT 23568 / 27753 / 7773 |
| PVS DRC trước fill | 14, chỉ density |

## S5i: stream lại GDS với LEF LVT/HVT đã sửa FOREIGN (`07s_stream.tcl`, L-43)

```bash
bash physical_design/v2/make_mvt_libs.sh      # thêm v2_libs/gsclib045_{lvt,hvt}_macro.lef: FOREIGN = tên MACRO (487/487)
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 07s
```

```tcl
# probe (scripts/probes/foreign_probe.tcl): get_db base_cell:INVX1LVT .foreign_cells -> foreign_cell:INVX1
# set_db ... .name -> IMPDBTCL-252 (read-only)
read_db $DB(final) -lef_files [list $LEF_TECH $LEF_MACRO v2_libs/gsclib045_lvt_macro.lef v2_libs/gsclib045_hvt_macro.lef]
# gate: mọi base_cell *VT có .foreign_cells.name == .name  -> FOREIGN_MISMATCH = 0 of 974
write_stream results/sa_top_final.gds -map_file config/streamOut_gpdk045_assura_lvs.map \
    -merge {gsclib045.gds gsclib045_lvt.gds gsclib045_hvt.gds} -mode all -unit 2000 -structure_name sa_top \
    -report_file reports/finish/streamout_07s.rpt
```

Kết quả: 54 s, không còn `IMPOGDS-4003`. GDS cũ được giữ lại là `sa_top_final_l43.gds`. Từ nay `01_init.tcl` dùng LEF trong `v2_libs`.

## S5j: sửa lỗi Vt theo PVS (L-44)

```bash
ANT_PTS=/dev/null RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 06v   # vòng này không làm ECO antenna
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 07
```

```tcl
# common.tcl: apply_dont_use thêm INVX6LVT; proc vt_fill1_gaps -> dict LVT|HVT -> các FILL1 có 2 ô bên cùng Vt (get_obj_in_area ngay ngoài cạnh bbox)
# 06v_viafix.tcl
set inv6 [get_db [get_db insts -if {.base_cell.name == INVX6LVT}] .name]
eco_update_cell -insts $inv6 -cells INVX6
opt_design -post_route -drv ...
opt_design -post_route -setup -hold -report_dir .../opt_inv6 -report_prefix sa_06v_inv6
# 07_finish.tcl, sau addFiller -markFixed
set fi [get_db insts $fl]
set_db $fi .place_status placed                  ;# fixed -> IMPOPT-3585, eco_update_cell bỏ qua
set_db eco_refine_place false                    ;# nếu không: IMPSP-2002 Density too high mỗi instance
set_db eco_check_logical_equivalence false       ;# nếu không: IMPOPT-3750 FILL1 / FILL1LVT không tương đương
eco_update_cell -insts $fl -cells FILL1$vt       ;# vt = LVT | HVT
set_db eco_check_logical_equivalence true
set_db $fi .place_status fixed
# cổng: FINISH_GATE ... invx6lvt=0 foreign=0 vt_fill1_gaps=0
```

Probe kiểm cách đổi (`scripts/probes/fill_probe.tcl`, đọc `sa_07_final.enc`, không ghi DB): 5 LVT + 5 HVT, `moved=0`, `status=fixed`.

| Lần | Log | Kết quả |
|---|---|---|
| 06v | `06v_viafix.log3`, 748 s | `INVX6LVT_SWAP = 4`, `VIAFIX_POINTS = 6`, cổng 0/0/0/0 |
| 07 lần 1 | `07_finish.log6` | `vt_fill1_gaps=5663` (IMPOPT-3585) |
| 07 lần 2 | `07_finish.log7` | `IMPOPT-3750` |
| 07 lần 3 | `07_finish.log8`, 358 s | `VT_FILL1_SWAP LVT = 5245`, `HVT = 418`, `VT_FILL1_GAPS_LEFT = 0`, cổng sạch. Setup +0.018 / hold +0.015 ns, 11.926 mW |

## S5k: ECO antenna (L-41) và fill Oxide bằng DECAP2 (L-45)

```bash
ANT_PTS=$PWD/$D/pvs/ant_cont_pts_l41.txt RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 06v
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 06v     # vòng 2: 3 điểm via stack sinh ra khi route lại
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 07
```

```tcl
# 06v: net tại điểm PVS (wire đúng layer của rule, box -0.1..+0.2 quanh đỉnh đầu của polygon)
eco_add_repeater -net $n -cells BUFX2 -relative_distance_to_sink 0.5 -name ANTBUF_$i -new_net_name ANTNET_$i
eco_add_repeater -net $n -cells BUFX2 -location {mx my} ...        ;# net > 1 tải (IMPOPT-3135)
set abuf [get_db insts -if {.base_name == ANTBUF_*}]                ;# tên có hierarchy
delete_routes -net <net gốc + net mới> ; route_eco
# 07: fill Oxide
eval_legacy { addFiller -cell DECAP2 -prefix DECAP -doDRC -fitGap -markFixed }
# xóa DECAP2 có wire Metal1 trong bbox +-0.1 um (get_obj_in_area -obj_type wire, .layer.name == Metal1)
# xóa DECAP2 có ô trái/phải là cell khác DECAP2 (OXIDE.SP.3)
delete_inst -inst $bad
eval_legacy { addFiller -cell FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 -prefix FILLER -doDRC -fitGap -markFixed }
connect_global_net VDD -type pg_pin -pin_base_name VDD -inst_base_name *
connect_global_net VSS -type pg_pin -pin_base_name VSS -inst_base_name *
```

| Lần | Log | Kết quả |
|---|---|---|
| 06v | `06v_viafix.log4` | `IMPOPT-3135` (net 2 tải) |
| 06v | `06v_viafix.log5` | `ANTFIX_BUFFERS = 0` (đếm sai do tên có hierarchy), cổng chặn |
| 06v | `06v_viafix.log6`, 310 s | 16 buffer, cổng sạch |
| 07 | `07_finish.log9` | DECAP10..2: `drc=5568` EndOfLine |
| 07 | `07_finish.log10` | chỉ DECAP2: `drc=54447` (short M1) |
| 07 | `07_finish.log11` | lọc theo M1: drc 0. PVS `OXIDE.SP.3` ≥ 1000 |
| 06v | `06v_viafix.log7`, 268 s | 3 điểm via stack, 2 net |
| 07 | `07_finish.log12`, 529 s | `DECAP_M1_CONFLICT = 20388`, `DECAP_STDCELL_ABUT = 25908`, `DECAPS = 199534`, cổng sạch. Setup +0.014 / hold +0.007 ns |

Probe: `decap_probe.tcl`, `decap_probe2.tcl`, `decap_probe3.tcl`, `oxsp_probe.tcl`, `ant_probe5..7.tcl`.

## S6a: Quantus signoff extraction (`08q_quantus.tcl`, L-46)

```bash
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 08q
```

```tcl
read_db $DB(final) -lef_files [lef_list]
set_db extract_rc_engine post_route
set_db extract_rc_effort_level signoff                      ;# Quantus QRC standalone
set_db extract_rc_coupled true
set_db extract_rc_lef_tech_file_map physical_design/v2/qrc_layer.map   ;# CCL: extraction_setup -technology_layer_map ...
extract_rc
write_parasitics -rc_corner $c -spef_file results/spef/sa_top_$c.spef  ;# RC_WORST_125 RC_WORST_0 RC_BEST_125 RC_BEST_0
time_design -post_route -expanded_views ... ; time_design -post_route -hold -expanded_views ...
```

Kết quả: `logs/08q_quantus.log1`, 397 s. Setup −0.063 ns (26 path), hold +0.008 ns, max_tran 6 net.

## S6c: opt sau route trên RC signoff (`06s_signoff_opt.tcl`, L-48, L-49)

```bash
# chain_s6d: 06v (antenna 7 net) -> 06s -> 07 -> PVS -> 08q -> 08t
RUN_TAG=p3p4_u60_mvt VT=multi bash physical_design/v2/run_pnr_v2.sh 06v 06s 07
```

```tcl
read_db $DB(route) -lef_files [lef_list] ; apply_dont_use
set_db design_flow_effort extreme
set_db route_design_with_timing_driven true ; set_db route_design_with_si_driven true
set_db route_detail_use_multi_cut_via_effort high ; set_db route_detail_fix_antenna true
set_db opt_hold_target_slack 0.03
set_db opt_setup_target_slack 0.03                          ;# lượt 1 = 0: Tempus -0.018 ns
set_db extract_rc_engine post_route ; set_db extract_rc_effort_level signoff
set_db extract_rc_coupled true ; set_db extract_rc_lef_tech_file_map physical_design/v2/qrc_layer.map
time_design -post_route -expanded_views ... ; time_design -post_route -hold -expanded_views ...   ;# before
opt_design -post_route -setup -hold -report_dir reports/route/06s/opt -report_prefix sa_06s
route_eco -fix_drc                                           ;# tối đa 3 vòng, tới khi check_drc = 0
check_drc ; check_connectivity -type regular ; check_antenna ; check_place
write_db $DB(route)                                          ;# cài đặt extraction signoff lưu trong DB: 07 cũng tính trên RC signoff
# 06v: đánh số ANTBUF_n tiếp từ chỉ số lớn nhất (L-49)
regexp {ANTBUF_(\d+)$} [get_db $o .base_name] -> k
```

| Lần | Log | Kết quả |
|---|---|---|
| 06s lượt 1 (target setup 0) | `06s_signoff_opt.log` | setup −0.063 → +0.006 ns, sau 07 −0.006 ns; Tempus −0.018 ns |
| 06v | `06v_viafix.log8` | `IMPOPT-6218 Instance 'u_csr/ANTBUF_8' already exists`, cổng chặn |
| 06v | `06v_viafix.log9`, 774 s | `ANTFIX_BUFFERS = 7`, cổng sạch |
| 06s lượt 2 | `06s_signoff_opt.log1`, 2573 s | setup +0.032 ns, hold +0.013 ns, `SIGNOFF_OPT_GATE drc=0 conn_problems=0 antenna=0 invx6lvt=0` |
| 07 | `07_finish.log14`, 912 s | setup +0.031 / hold +0.013 ns, DRV 0, 58308 cell, 162136.728 µm² |

08q thêm SDF signoff cho GLS (`08q_quantus.log3`):

```tcl
write_sdf results/sa_top_signoff_slow.sdf -max_view FUNC_SETUP_VIEW -min_view FUNC_SETUP_VIEW -typical_view FUNC_SETUP_VIEW \
    -target_application verilog -interconnect all -recompute_delay_calc
write_sdf results/sa_top_signoff_fast.sdf -max_view FUNC_HOLD_VIEW  -min_view FUNC_HOLD_VIEW  -typical_view FUNC_HOLD_VIEW  ...
```

## S7g: signal EM (`08e_signal_em.tcl`)

```bash
RUN_TAG=p3p4_u60_mvt VT=multi CLK_PERIOD=3.4 bash physical_design/v2/run_pnr_v2.sh 08e
```

```tcl
read_db $DB(final)
set_default_switching_activity -input_activity 0.2 -period $::env(CLK_PERIOD)
propagate_activity -set_net_frequency true
set_db check_ac_limit_ict_em_models [em_ict_file $GPDK/ict/GPDK045_rcworst.ict voltus/GPDK045_rcworst_em.ict]   ;# ICT chỉ có em_model (L-54)
set_db check_ac_limit_use_qrc_tech true
set_db check_ac_limit_em_temperature 125
set_db check_ac_limit_out_file reports/em/signal_em.rpt
check_ac_limits
```

Kết quả: `logs/08e_signal_em.log`, 246 s, `A total of 0 AC Limit violations`. Phân tích 64083 net, bỏ qua 4790 net (xem `reports/em/signal_em.rpt.skipped_nets`). `help check_ac_limits` khi chưa có design chỉ in ra `-help`.
