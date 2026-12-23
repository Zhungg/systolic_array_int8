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
edit_pin -pin <a_data[0..63] a_valid a_bank a_ready>  -side Left   -layer Metal3 -spread_type center \
    -spacing 7.0 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin <w_data[0..63] w_valid w_bank w_ready>  -side Top    -layer Metal4 -spread_type center \
    -spacing 7.0 -unit micron -snap track -spread_direction clockwise -fix_overlap -fixed_pin
edit_pin -pin <c_data[0..255] c_valid c_ready>        -side Bottom -layer Metal4 -spread_type center \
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
