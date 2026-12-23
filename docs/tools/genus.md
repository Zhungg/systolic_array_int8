# Genus Synthesis Solution

- **Phiên bản:** `Version: 23.11-s100_1` (header của `genus.log`). Giao diện Stylus CUI.
- **Thư viện:** `$LIB_SLOW` (gsclib045 slow), chỉ có SVT. `OAI32X1` đặt `dont_use`.

## S2: synth thử 3 kiến trúc MAC (D3)

- **Script:**
  - `synthesis/v2/run_syn_trial.sh` (driver: sinh SDC, chạy Genus, parse report ra CSV).
  - `synthesis/v2/syn_trial.tcl` (flow Genus).
  - SDC sinh bằng `constraints/v2/gen_sdc_v2.sh` với `SDC_TOOL=genus` (không dùng `-datapath_only`, L-15).
- **Lệnh:**
  ```bash
  CLK_PERIOD=2.4 ARCHS="0 1 2" bash synthesis/v2/run_syn_trial.sh
  # bên trong, cho từng arch:
  genus -no_gui -batch -files synthesis/v2/syn_trial.tcl -log logs/genus </dev/null > logs/console.log 2>&1
  ```
- **Các bước trong `syn_trial.tcl`:**
  1. `read_libs`, rồi `read_hdl -sv`, rồi `elaborate sa_top -parameters {{MAC_ARCH a}}`, rồi `check_design -all`.
  2. Giữ bộ đồng bộ: `.ungroup_ok false` và `.boundary_opto false` trên hinst `sa_sync2*` và `sa_rst_sync*`. Sau `syn_map`, đặt `.preserve true` cho flop `sync_ff*` và `rst_ff*`.
  3. `read_sdc`. Dừng nếu có lệnh SDC lỗi. Sau đó `check_timing_intent -verbose`.
  4. `lp_insert_clock_gating true`, `auto_ungroup none`. Đặt effort high cho `syn_generic`, `syn_map` và `syn_opt` (D11).
  5. Report: `report_timing` (clk, pclk, đường vào PE), `report_area`, `report_gates`, `report_clock_gating`, `report_power`, `report_qor`. Sau đó `write_hdl`.
- **Kết quả:** 3 kiến trúc đều có WNS clk = 0 ở 2.4 ns. Chọn arch 0 (D3). Bảng số liệu đầy đủ nằm trong `docs/PNR_LOG_vi.md` (bảng synth thử S2) và `synthesis/v2_runs/trial_summary.csv`.
- **Lỗi đã gặp:** L-13 tới L-18 trong `docs/PNR_LOG_vi.md`:
  - Đường găng postproc.
  - `-datapath_only`.
  - Max delay CDC quá chặt.
  - Parse `qor.rpt` lấy nhầm bảng Clock Period.
- **Sau S3:** RTL đã bỏ `MAC_ARCH`, nên `syn_trial.tcl` chỉ chạy được trên tag `s2-mac-trials`. Flow S4 (MMMC, DFT, LEC) sẽ dùng script mới.

## S3: synth + scan insertion (gate G5, G6)

- **Script:**
  - `synthesis/v2/run_syn_dft.sh`: sinh SDC Genus, chạy Genus, in các dòng `G5_*`.
  - `synthesis/v2/syn_dft.tcl`.
- **Lệnh:**
  ```bash
  CLK_PERIOD=2.4 bash synthesis/v2/run_syn_dft.sh       # -> synthesis/v2_runs/dft_p2p4/
  genus -no_gui -batch -files synthesis/v2/syn_dft.tcl -log logs/genus </dev/null > logs/console.log 2>&1
  ```
- **Thứ tự lệnh DFT trong `syn_dft.tcl`:**
  ```tcl
  set_db dft_scan_style muxed_scan ; set_db dft_prefix dft_
  define_test_signal -name scan_en   -function shift_enable    -active high -create_port scan_en
  define_test_signal -name test_mode -function test_mode       -active high test_mode
  define_test_signal -name rst_n     -function async_set_reset -active high rst_n
  define_test_signal -name PRESETn   -function async_set_reset -active high PRESETn
  define_test_clock  -name tclk  -domain dclk  -period 2400  clk
  define_test_clock  -name tpclk -domain dpclk -period 10000 PCLK
  set_case_analysis 0 [get_ports scan_en]
  set_db lp_insert_clock_gating true
  set_db [get_db designs sa_top] .lp_clock_gating_test_signal [get_db test_signals scan_en]
  check_dft_rules ; syn_generic ; syn_map ; check_dft_rules
  define_scan_chain -name chain_<i> -sdi scan_in_<i> -sdo scan_out_<i> -create_ports -domain dclk   ;# i = 0..7
  define_scan_chain -name chain_p -sdi scan_in_8 -sdo scan_out_8 -create_ports -domain dpclk
  connect_scan_chains ; syn_opt ; check_dft_rules
  report_scan_setup ; report_scan_chains ; report_clock_gating ; check_design -all ; report_qor
  write_hdl ; write_sdc ; write_scandef
  ```
- **Cú pháp đã kiểm bằng `-help`:** `define_test_clock`, `define_scan_chain`, `define_test_signal`. Danh sách attribute lấy bằng `get_db attributes *clock_gating*test*`.
- **Kết quả:** xem bảng S3 và L-23, L-24 trong `docs/PNR_LOG_vi.md`. Một lần chạy mất khoảng 1050–1180 s.
- **Lỗi trong script kiểm tra của tôi:** `.is_scan` và `.is_integrated_clock_gate` đều báo `Unrecognized attribute. [TUI-183]`. Đã chuyển sang lọc ICG bằng `.base_cell.name == TLATNTSCA*`.
