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
- **Sinh lại hand-off cho Modus từ DB** (run G5 được tạo trước khi `syn_dft.tcl` có `write_dft_atpg`):
  ```bash
  cd synthesis/v2_runs/dft_p2p4
  DB=outputs/sa_top_v2_dft.db genus -no_gui -batch -files ../../v2/write_atpg_from_db.tcl -log logs/genus_wratpg </dev/null > logs/wratpg_console.log 2>&1
  ```
  Trong file: `read_db $::env(DB)` rồi `write_dft_atpg -library $::env(SIM_LIB_FUNC)`. Kết quả là thư mục `test_scripts/`.
- **Lỗi trong script kiểm tra của tôi:** `.is_scan` và `.is_integrated_clock_gate` đều báo `Unrecognized attribute. [TUI-183]`. Đã chuyển sang lọc ICG bằng `.base_cell.name == TLATNTSCA*`.

## S4a: synth + DFT với PLE (dây ước lượng từ LEF + QRC), quét chu kỳ

- **Script:** `synthesis/v2/run_syn_dft.sh` và `synthesis/v2/syn_dft.tcl`, giống S3, bật thêm `PLE=1`.
- **Lệnh** (3 run chạy song song, mỗi run 1 license Genus):
  ```bash
  CLK_PERIOD=2.4 PLE=1 RUN_TAG=s4a_p2p4 bash synthesis/v2/run_syn_dft.sh > synthesis/v2_runs/s4a_p2p4.out 2>&1 &
  CLK_PERIOD=2.2 PLE=1 RUN_TAG=s4a_p2p2 bash synthesis/v2/run_syn_dft.sh > synthesis/v2_runs/s4a_p2p2.out 2>&1 &
  CLK_PERIOD=2.0 PLE=1 RUN_TAG=s4a_p2p0 bash synthesis/v2/run_syn_dft.sh > synthesis/v2_runs/s4a_p2p0.out 2>&1 &
  ```
- **Phần PLE trong `syn_dft.tcl`** (sau `read_libs`, trước `read_hdl`):
  ```tcl
  read_physical -lefs [list $::env(LEF_TECH) $::env(LEF_MACRO)]
  set_db qrc_tech_file $::env(QRC_RCWORST)
  ```
  - `LEF_TECH` = `/home/EDA/PDK/GPDK45/gsclib045_all_v4.8/gsclib045/lef/gsclib045_tech.lef`
  - `LEF_MACRO` = `.../gsclib045/lef/gsclib045_macro.lef`
  - `QRC_RCWORST` = `/home/EDA/PDK/GPDK45/gpdk045_v_6_0/qrc/rcworst/qrcTechFile`
  - Report ghi `Interconnect mode: global` và `Area mode: physical library`. Diện tích theo LEF bằng diện tích theo lib, ví dụ `SDFFHQX1`: LEF 5 × 1.71 = 8.55, lib `area : 8.55`. Vì vậy diện tích PLE so trực tiếp được với S3.
- **Kết quả** (`report_qor`, `report_area`, `report_power`):

  | Run | Chu kỳ clk | WNS clk (ps) | TNS clk (ps) | Số đường vi phạm | WNS pclk (ps) | Diện tích cell (µm²) | Công suất (mW) | Thời gian chạy |
  |---|---|---|---|---|---|---|---|---|
  | `dft_p2p4` (S3, không PLE) | 2.4 ns | 0 | 0 | 0 | +4353 | 170121 | 7.70 | — |
  | `s4a_p2p4` | 2.4 ns | −872.7 | −1135160 | 1793 | +3008 | 272740 | 24.30 | 2642 s |
  | `s4a_p2p2` | 2.2 ns | −1036.4 | −1507103 | 2110 | +3008 | 277748 | 26.48 | 2458 s |
  | `s4a_p2p0` | 2.0 ns | −1234.7 | −1941215 | 2292 | +3008 | 279517 | 29.34 | 2336 s |
  | `s4a_p2p8` | 2.8 ns | −420.5 | −405990 | 1491 | +3008 | 274787 | 20.73 | 2906 s |
  | `s4a_p3p0` | 3.0 ns | −231.3 | −164357 | 1242 | +3008 | 277722 | 19.60 | 2973 s |
  | `s4a_p3p2` | 3.2 ns | −47.2 | −8867 | 353 | +3008 | 248547 | 16.09 | 3063 s |
  | `s4a_p3p4` | 3.4 ns | 0 | 0 | 0 | +3008 | 209036 | 12.85 | 2065 s |
  | `s4a_p3p6` | 3.6 ns | 0 | 0 | 0 | +3008 | 204794 | 11.18 | 1687 s |

  Lượt 2 (2.8–3.6 ns) cũng chạy 5 run song song, cùng lệnh, chỉ đổi `CLK_PERIOD` và `RUN_TAG`.
  - WNS = 0 nghĩa là Genus dừng tối ưu khi chạm 0. Đây không phải margin thật.
  - Mọi run đều có `Total number of DFT violations: 0` (`reports/dft_rules_final.rpt`).

  Cả 8 run đều đạt các điểm sau: DFT giữ nguyên (8756 flop, ICG TE = scan_en ở mọi ICG); `SYNC_FLOPS_PRESERVED = 20`; `OAI32X1_INSTANCES = 0`.
- **Phân tích `s4a_p2p4`** (đọc lại DB bằng `read_db outputs/sa_top_v2_dft.db`, rồi chạy `report_timing -from/-to <tập flop>` và lọc pin D có `.slack < 0`):
  - Endpoint âm theo khối: postproc `g_pp[*].u_pp` 577, PE `u_array/...u_pe` 704, `u_outbuf` 512.
  - Phân bố slack: 1204 endpoint dưới −600 ps, 354 trong khoảng −600..−300, 235 trong khoảng −300..0.
  - Đường xấu nhất theo từng loại:
    - `s_q_reg` vào `ph_q_reg` (bộ nhân P2 33×9 của postproc): −872 ps.
    - `cfg_reg` vào `u_outbuf/c_data_reg` (clamp P4): −872 ps.
    - PE `a_bank_out_reg` vào `p_q_reg` (MAC): −771 ps.
  - So với S3: tải trên net fanout-1 khoảng 0.4 fF ở S3 (chỉ có cap của pin, wire-load bằng 0), lên khoảng 3.7 fF ở PLE. Mỗi tầng chậm thêm vài chục ps; một đường khoảng 17 tầng nên chậm thêm khoảng 870 ps.
  - Kết luận: 2.4 ns ở S3 chỉ đạt nhờ mô hình không tính dây. Có dây (rcworst) thì không chu kỳ nào trong khoảng 2.0–2.4 ns đạt. Diện tích tăng 60% vì Genus upsize cell (logic từ 95103 lên 178880 µm²) để cố đóng timing.
- **Chu kỳ nhỏ nhất đạt timing với PLE rcworst:** 3.4 ns (294 MHz). Ở 3.2 ns còn −47 ps. Từ 3.2 ns lên 3.4 ns, diện tích giảm từ 248547 xuống 209036 µm², vì khi đã đạt timing thì Genus thôi upsize.

## S4d: công suất theo activity thật (TCF từ GLS)

- **Script:** `synthesis/v2/power_tcf.tcl`, chạy trong `synthesis/v2_runs/s4a_p3p4`.
- **Lệnh:**
  ```bash
  DB=outputs/sa_top_v2_dft.db TCF=tb/v2/work_gls/s4a_p3p4_t3.4/t_power_s1.tcf TCF_INST=dut OUT=reports/power_s4d_tpower \
    genus -no_gui -batch -files synthesis/v2/power_tcf.tcl -log logs/genus_power_tpower </dev/null > logs/power_tpower_console.log 2>&1
  ```
  Nội dung `power_tcf.tcl`:
  ```tcl
  read_db $::env(DB)
  report_power > $::env(OUT)_vectorless.rpt
  help read_tcf
  read_tcf -tcf_instance $::env(TCF_INST) $::env(TCF)
  report_power                         > $::env(OUT)_tcf.rpt
  report_power -by_hierarchy -levels 3 > $::env(OUT)_tcf_hier.rpt
  ```
- **Cú pháp kiểm bằng `help read_tcf`:** `read_tcf [-scale] [-update] [-weight] [-verbose] [-nocase] [-hinst] [-tcf_instance] [-scale_to_sdc_frequency] <file>`. Genus gọi engine Joules (`RPT-16`).
- **Lỗi lần đầu:** đặt `TCF_INST=tb_sa_top.dut` thì gặp `Error : STIM-1003 [StimError] No signals are monitored, this could be because of wrong dut_instance or wrong stimulus file.` Khi đó `report_power` vẫn chạy ở chế độ vectorless, nên số liệu ra giống hệt bản không có TCF. Nguyên nhân là `dumptcf -scope tb_sa_top.dut` ghi instance gốc trong TCF thành `instance("dut")`. Sửa bằng `TCF_INST=dut`. Log sau khi sửa có `STIM-0001 Found top instance /dut` và `-mode : lp_asserted`.
- **Kết quả** (`reports/power_s4d_*`):

  | Activity | Workload | Leakage | Internal | Switching | **Tổng** |
  |---|---|---|---|---|---|
  | Vectorless (mặc định) | — | 0.0056 mW | 5.909 mW | 6.933 mW | 12.85 mW |
  | TCF `t_rand_gemm` | 614 row / 14.16 µs, `a_valid` 0.147 | 0.0056 mW | 1.854 mW | 1.782 mW | 3.64 mW |
  | **TCF `t_power`** | 1024 row / 4.605 µs, `a_valid` 0.756 | 0.0056 mW | 7.160 mW | 7.397 mW | **14.56 mW** |

  Công suất `t_power` theo khối: `u_array` 7.83 mW, 8 × `u_pp` tổng 5.44 mW (0.51–0.85 mW mỗi khối), `u_outbuf` 0.23 mW, `u_csr` 0.014 mW.
- **Hiệu năng** (tính từ log TB và TCF; 1 MAC = 2 op):
  - Peak: 64 MAC × 2 × 294.1 MHz = 37.65 GOPS.
  - `t_power`: 1024 row × 64 MAC × 2 = 131072 op trong 4.6053 µs, tức **28.46 GOPS**. Mức sử dụng là 1024 row / 1354.5 cycle = 75.6%, đã tính cả lúc khởi động, cấu hình và xả pipeline.
  - Hiệu suất năng lượng: 28.46 GOPS / 14.56 mW = **1.95 TOPS/W**.
- **Giới hạn của các số này:** đây là netlist sau synth. Chưa có cây clock (clock 0.38 mW chỉ gồm ICG và chân CK), dây chỉ là ước lượng PLE, corner slow 0.9 V 125 °C. Sẽ đo lại bằng Voltus sau PnR.
