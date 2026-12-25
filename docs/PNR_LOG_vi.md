# Nhật ký PnR – lỗi gặp phải và cách sửa

Sổ này ghi các lỗi theo mẫu **Hiện tượng → Nguyên nhân → Cách sửa → Bằng chứng**. Mọi con số đều lấy từ log và report của chính lần chạy được ghi.

## Môi trường

| Mục | Lab (v1.0-lab) | Alma (WSL2, từ 2026-12-22) |
|---|---|---|
| Innovus | 20.10-p004_1 | 23.11-s109_1 (`innovus23`) |
| Genus | 20.10 | 23.11-s100_1 |
| Modus | 20.1 | 20.1 |
| Xcelium | — | 23.09-s007 |
| Conformal LEC | — | 23.2 |
| PDK | `/eda/PDK` | `~/PDK/GPDK45` (chỉ đọc) |
| Cell model GLS/LEC | `counter_design_database_45nm` (lab) | `gsclib045/verilog/slow_vdd1v0_basicCells.v` |

## Baseline 200 MHz chạy lại trên Alma (`runs/baseline_200_alma`)

| Hạng mục | Alma | Lab |
|---|---|---|
| Genus cell / area (µm²) | 19045 / 72142.232 | 18358 / 72262.616 |
| Genus slack | +0.838 ns | — |
| Setup WNS post-route = signoff (FUNC_SETUP_VIEW) | +0.493 ns, TNS 0 | +0.634 ns |
| Hold WNS (FUNC_HOLD_VIEW) | +0.006 ns, TNS 0 | +0.012 ns |
| DRV (cap/tran/fanout/length) | 0 | 0 |
| Density sau route / sau filler | 61.626% / 100% | — / 100% |
| Overflow global route | 0.09% H + 0.22% V | 0.03% H + 0.12% V |
| DRC / antenna / connectivity / check_place | sạch | sạch |
| Power (vectorless) | 6.5165 mW | 6.9290 mW |
| IR tĩnh max (Voltus ERA, `eivdb-summary.json`) | VDD 1.423 mV, VSS 1.446 mV, hiệu dụng VDD−VSS 2.868 mV | 1.526 mV (chưa rõ là net nào) |
| GLS: syn, route zero-delay, route SDF fast | PASS | PASS (syn) |
| GLS: route SDF slow | data errors 0, reset errors 1 (xem L-06) | chưa từng chạy |
| ATPG (Modus 20.1, FULLSCAN, 8 chain × 597) | TCov 99.84%, ATCov 99.99% (172120/172392, 271 redundant, 1 untested) | 99.99% |

Thời gian chạy trên Alma: synth 297 s, PnR 01–04 khoảng 6 phút, 05 347 s, 06 286 s, 07 123 s, 08 269 s.

---

## L-01. `05_cts`: IMPCCOPT-2440 khi port sang Innovus 23.1

- **Hiện tượng.** Stage 05 dừng sau 45 s:
  `**ERROR: (IMPCCOPT-2440): The input db is PODv2. Please try clock_opt_design.`
- **Nguyên nhân.** Từ Innovus 23.1, DB do `place_opt_design` ghi ra có định dạng PODv2. Trên DB PODv2, `ccopt_design` không còn được phép chạy. Script lab dùng `ccopt_design`, vốn chạy được trên 20.10.
- **Cách sửa.** Trong `05_cts.tcl`, đổi `ccopt_design -check_cts_config` và `ccopt_design` thành `clock_opt_design -check_cts_config` và `clock_opt_design`. Phần còn lại giữ nguyên để kết quả so được với baseline. Lệnh `clock_opt_design` gồm CTS, route clock và opt post-CTS.
- **Bằng chứng.** `logs/05_cts.log` (lỗi) và `logs/05_cts.log1` (0 `**ERROR`, có `STAGE_05_CTS_DONE` ở dòng 5928).

## L-02. `run_pnr.sh` báo FAIL giả do đọc nhầm log cũ

- **Hiện tượng.** Sau khi sửa L-01, `run_pnr.sh 05` vẫn in `*** 05_cts FAILED`, dù CTS đã chạy xong.
- **Nguyên nhân.** Innovus không bao giờ ghi đè log. Khi `logs/05_cts.log` đã có, lần chạy sau ghi sang `05_cts.log1`, `.log2`... Script lại grep `STAGE_05_.*_DONE` trong `05_cts.log`, tức log cũ của lần fail.
- **Cách sửa.** `run_pnr.sh` chọn log mới nhất bằng `ls -t logs/$name.log logs/$name.log[0-9]*`, rồi in tên log đã kiểm.
- **Bằng chứng.** `logs/05_cts.log1:5928: STAGE_05_CTS_DONE`.
- **Giả thuyết, chưa kiểm chứng.** Lần chạy đầu ở lab (`pnr.out`) fail ở `06_route` với 4 error, và log đó bị lần chạy sau (`pnr_run2.out`) ghi đè. Rất có thể đó cũng là cùng cơ chế log cũ/mới này.

## L-03. ATPG Modus 20.1 trên Alma (đã sửa)

| Lần | Cách chạy | Kết quả |
|---|---|---|
| 1 | `run_atpg.sh` (wrapper `~/bin/modus`, env `~/.bashrc`) | `ERROR (TDA-011): Failed to obtain a license ... Modus_common_ui (1)`. `CDS_LIC_FILE` không có `modus.lic`. |
| 2 | `source ~/modus_env.sh` rồi `run_atpg.sh` | Vẫn TDA-011. `run_atpg.sh` source `flow_config.sh`, file này nạp lại `~/.bashrc` (vì `xrun` không có trong PATH của modus_env) nên mất `modus.lic`. |
| 3 | `flow_config.sh` rồi `modus_env.sh` | License qua. Lỗi `invalid command name "create_app"` (`~/.testderc` dòng 12, `package require Methodology`). |
| 4 | `env -i` + `modus_env.sh` | Qua `create_app`. Lỗi `line 17: ... can't read "option": no such variable` (`set_option stdout summary`). Modus đứng ở prompt 47 phút. |
| 5 | `unset DISPLAY` + `modus_env.sh` | Giống lần 4. `DISPLAY` có sẵn (WSLg) khiến `modus_env.sh` không bật `CDS_ET_LOAD_NODISPLAY_FRAMEWORK`, đó là nguyên nhân của `create_app`. |
| 6 | Như lần 5, chạy bản script đã bỏ `set_option`, `set_db stop_on_severity`, `-messagecounteach` | Lỗi `line 28: ... invalid command name "get_parse_style"` (`build_model`). |
| 7 | `modus_env.sh` (license) + wrapper `~/bin/modus` | `create_app` |

- **Nhận định sau 7 lần thử.** License đã giải quyết. Framework Tcl của Modus 20.1 nạp không đủ khi chạy batch. Lỗi không nằm ở script do Genus sinh ra: dòng `set_option stdout summary` có sẵn trong script lab, và lab chạy được (trên máy khác).
- **Nguyên nhân 1: thiếu shared library.** Trong `fwinit.tcl`, lệnh nạp lib được bọc trong `catch {load $getdb}`, nên khi lỗi thì không báo gì. `ldd tb/lib/64bit/libTBXgetset.so` cho `not found` với `libmpi.so.40`, `libopen-pal.so.40`, `libitcl3.4.so`, `libicu*.so.42` và `liboa*.so`. Cả 5 nhóm lib đều có trong cây cài đặt (`tb/openmpi/lib`, `tcltk/install/lib`, `lib/64bit/RHEL/RHEL7`, `oa_v22.60.030/lib/linux_rhel60_64/opt`), nhưng launcher không thêm các thư mục này trên Alma 9. Các lệnh C `create_app`, `get_parse_style`, `define_metric`... nằm trong `libTBXgetset.so`/`libTBXmetric.so`, nên khi lib không nạp được thì mất hết.
- **Nguyên nhân 2: bản cài bị sửa tay.** `/opt/eda/cadence/MODUS201` là squashfs read-only. 4 file `fwinit.tcl`, `fwPrompt.tcl`, `fwTui.tcl`, `fwComplete.tcl` có mtime 2026-11-28, các file khác là 2022-05-03. `fwinit.tcl` bị chèn 24 dòng stub rỗng trước header Cadence, `fwTui.tcl` bị chèn 1 dòng. Trong số đó có `namespace eval TCM { proc defineCmdArg {args} {} }`, `proc set_db {args} {}`, `proc get_db {args} { return "modus" }`. Dòng `source .../etc/stylus/styluskit.modus.tcl` cũng bị comment thành `# #`. Có lẽ những stub này được thêm vào để Modus khởi động được khi lib còn thiếu. Hệ quả là stub `TCM::defineCmdArg` ghi đè lệnh C thật, nên mọi lệnh mất bảng tham số và báo `ERROR (TCM-96): Failed to parse arguments for command "vpwd" because arguments have not been defined for the command.`
- **Cách sửa (không động vào bản cài).**
  1. `synthesis/modus_overlay.sh`: copy `tb/tcl` (13 MB) sang `~/eda_overlay/modus201_tcl`, xóa 24 + 1 dòng stub, mở lại dòng `styluskit`. Trước khi sửa, script kiểm đúng layout stub; nếu bản cài thay đổi thì dừng. Bản copy là file của Cadence nên để ngoài repo.
  2. `synthesis/run_atpg.sh` dùng các biến Engineering Hot Fix có sẵn của launcher (`modus -helpehf`): `QF_TCL_PATH` trỏ vào overlay, `QF_LD_LIBRARY_PATH` thêm 4 thư mục lib. Script vẫn giữ `unset DISPLAY`, `source ~/modus_env.sh` và `timeout`. Script Genus gốc `runmodus.atpg.tcl` chạy nguyên bản, không cần patch nữa.
- **Bằng chứng.** `run_atpg.sh` rc=0 trong 38 s, không còn `TCM-96` hay `invalid command`. `log_verify_test_structures_FULLSCAN`: 8 chain controllable/observable, mỗi chain 597 bit (4774 flop). `log_create_logic_tests_FULLSCAN_sa_top_atpg`: `Total Static 172392 172120 0 271 1 99.84 99.99`. Vector Verilog nằm ở `test_scripts/testresults/verilog/`.

## L-04. LEC `sa_dft_lec.do` còn non-equivalent (có từ lab)

- **Hiện tượng.** `Non-equivalent 72 + 848`. Golden có `Not-mapped 1122` DFF và `Unreachable 72`. Kèm `// Warning: Key point mapping is incomplete`. Lab cũng ra 72/846.
- **Trạng thái.** Chưa xử lý (Phase 0, bước 4). Ở lab, bản dùng mapping của Genus (`sa_fvmap_dft_lec.do`) cho 5031 Equivalent.

## L-05. SDF slow có 91% IOPATH bằng 0, GLS slow sai dữ liệu (lỗi có từ lab)

- **Hiện tượng.** GLS route + SDF slow cho `*** TEST FAILED ***` với `data errors : 223`, sai từ row 1. Không có `Timing violation` nào. GLS SDF fast và GLS zero-delay đều PASS.
- **Debug.**
  1. Chạy lại với clock 20 ns: vẫn FAIL, giá trị sai giống hệt. Vậy lỗi không phải do timing.
  2. Xem đường reg→`c_out` trong STA: arrival max 0.704 ns, dư xa nửa chu kỳ 2.5 ns mà TB dùng để lấy mẫu.
  3. Thêm view hold ở corner slow (`FUNC_HOLD_SLOW_VIEW`): hold WNS +0.213 ns, không vi phạm.
  4. So VCD giữa slow và fast, lấy mẫu giữa chu kỳ. Net lệch đầu tiên là `u_array_g_row[0].g_col[7].u_pe_w_bank0_reg[0].Q` tại 119 ns.
  5. Ở slow, `w_q_reg[56].CK` lên lúc 110.128 ns và Q đổi cũng lúc 110.128 ns (clk→Q = 0). D của flop thu, qua MX2, cũng đổi lúc 110.128 ns, trước CK của nó (110.134 ns). Kết quả là hold race trong mô phỏng.
  6. Trong `sa_top_postroute_slow.sdf` có 53145/58492 IOPATH bằng `(0.000:0.000:0.000) (0.000:0.000:0.000)`, toàn bộ là cell datapath (ADDFX1, OAI22X1, MX2XL...). File SDF fast thì không có dòng nào như vậy.
- **Nguyên nhân.** `write_sdf -gate_level_sim_model` trong `07_finish.tcl`. Thử 7 biến thể `write_sdf` trên DB final: chỉ những biến thể có cờ này mới cho ra IOPATH = 0 (53145). Bỏ đúng cờ này thì còn 0. Cờ này chỉ gây lỗi khi xuất với setup view. SDF slow của lab (Innovus 20.10) cũng có 50672 IOPATH bằng 0, nhưng lỗi bị che vì lab chưa từng chạy GLS route với SDF slow.
- **Cách sửa.** Bỏ `-gate_level_sim_model`. Đổi `-recompute_delaycal -recompute_parallel_arcs` (deprecated, có cảnh báo `TCLCMD-1465`) thành `-recompute_delay_calc`.
- **Bằng chứng sau khi sửa.** Cả 2 SDF đều có 0 IOPATH bằng 0. GLS slow: `data errors : 0`.

## L-06. GLS SDF slow: `reset errors : 1` (ghi nhận, không sửa TB)

- **Hiện tượng.** `[2067000] ERROR async reset did not clear outputs`.
- **Nguyên nhân.** TB kéo `rst_n` xuống giữa 2 cạnh clock rồi kiểm sau `#0.5`. Thời gian đo được từ `rst_n` xuống đến khi `c_out`/`c_valid` về 0: **slow 1.475 ns, fast 0.391 ns**. Độ trễ gồm cây buffer reset (4774 flop), RN→Q và buffer output. STA không ràng buộc thời gian assert của reset bất đồng bộ.
- **Quyết định.** Giữ TB nguyên vẹn và ghi nhận đây là giới hạn của TB. Hướng cải thiện về sau là ràng buộc hoặc buffer lại cây reset trong PnR.
- **Ghi chú.** Có 157 vi phạm `$setuphold<hold>`, nằm ở t ≈ 2 ns (69 vi phạm, lúc khởi tạo X) và t ≈ 2067 ns (88 vi phạm, lúc assert reset). Không có vi phạm nào trên đường chức năng.

## L-07. Đọc sai số IR drop (lỗi báo cáo, đã sửa)

- **Hiện tượng.** Bản ghi đầu tiên của baseline Alma ghi "IR tĩnh max (VDD) 1.446 mV".
- **Nguyên nhân.** Dòng `Minimum, Average, Maximum IR Drop: 0.000V, 1.136mV, 1.446mV` trong `08_rail.log` là của **VSS**. Phần VDD trong các report text in điện áp node đã làm tròn tới 1 mV (`0.899V`), nên không đọc được drop chính xác từ đó.
- **Cách sửa.** `collect_metrics.py` đọc `Reports/EIVDB/eivdb-summary.json`, file có giá trị đầy đủ độ chính xác. VDD: 0.9 − 0.898577 = 1.423 mV. VSS: 1.446 mV. Hiệu dụng (VDD − VSS theo từng instance): 0.9 − 0.897132 = 2.868 mV. Cả 3 đều dưới giới hạn 45 mV (5% VDD).

## L-08. Derate OCV trong SDC bị Innovus 23.1 bỏ qua (đã sửa)

- **Hiện tượng.** Ở run thử `mtest01` (MMMC=multi, stage 01), log có `**WARN: (TCLCMD-1015): The set_timing_derate command is not currently supported as a constraint which can be loaded as part of your SDC file`. Như vậy derate ±5% chưa được áp.
- **Nguyên nhân.** Innovus 23.1 không đọc `set_timing_derate` trong SDC của constraint mode.
- **Cách sửa.** Bỏ `constraints/sa_top_ocv_derate.sdc`. Proc `apply_timing_mode` (trong `common.tcl`, gọi sau mỗi `read_db`) gọi `set_timing_derate -delay_corner <cả 4 corner> -early 0.95 / -late 1.05 -cell_delay`. Commit f525c44.
- **Bằng chứng.** Ở `p5p0_u60_multi`, log của các stage 01–07 có `TIMING_MODE ocv + cppr both, cell derate early 0.95 / late 1.05 on: DC_FF_RCB DC_FF_RCW DC_SS_RCB DC_SS_RCW` và không còn TCLCMD-1015.

## Phase 1 + 2 ở 200 MHz: base so với multi (`runs/summary.csv`)

| | `p5p0_u60_base` | `p5p0_u60_multi` |
|---|---|---|
| MMMC | 1 RC (.tch), 2 setup + 2 hold view | 4 RC/delay corner, 2 setup + 6 hold view, OCV + CPPR từ place, derate ±5% |
| Setup WNS func (ns) | +0.493 | **+0.050** |
| Hold WNS (ns) / view tệ nhất | +0.006 / FUNC_HOLD_VIEW | +0.009 / FUNC_HOLD_FF_RCW_VIEW |
| TNS setup/hold, DRV | 0 / 0 / 0 | 0 / 0 / 0 |
| Std cell / area (µm²) | 20108 / 74120.6 | 20838 / 75291.6 |
| Density route | 61.63% | 62.60% |
| Skew / insertion max (ns) | 0.037 / 0.151 | 0.046 / 0.167 |
| Power total (mW) | 6.5165 | 6.9238 |
| IR VDD / VSS / hiệu dụng (mV) | 1.423 / 1.446 / 2.868 | 1.811 / 1.838 / 3.649 |
| DRC / antenna / connectivity | 0 / 0 / 0 | 0 / 0 / 0 |
| Runtime 01–08 (s) | 1427 | 1579 |

- Run base cho đúng số của baseline (WNS +0.493, hold +0.006). Phase 1 (tham số hóa) không làm đổi kết quả.
- Ở multi, đường găng là `u_array_g_row[3].g_col[4].u_pe_g_mac_pipe.prod_q_reg[14]/D` (FUNC_SETUP_VIEW, SS + rcworst 125 C). Thông số: data path 4.571 ns, setup 0.191, uncertainty 0.150, required 4.626, slack 0.050. Cả top 10 path đều kết thúc ở `prod_q_reg[14]`, tức tầng nhân INT8 vào thanh ghi pipeline.
- Hệ quả: với signoff đa corner + derate, 200 MHz chỉ còn dư 50 ps. Fmax suy ra từ baseline 1 corner (≈ 229 MHz) không còn đúng.

## S0 (chuẩn bị v2): kiểm tool và DRC/LVS signoff trên layout v1 3.6 ns

Thực hiện ngày 2026-12-23. Log nằm ở `~/s0_tooltest` (ngoài repo).

- **Tool chạy được:**
  - Tempus, Voltus, Conformal (checkout Conformal_Ultra/Asic), Xcelium `-coverage`, PVS DRC/LVS.
  - VCS + `simv -cm` + URG, PrimeTime, Formality, DC (sau khi sửa L-12).
- **Tool không dùng được:**
  - Calibre: có binary nhưng gpdk045 không có deck Calibre.
  - Assura: có deck nhưng không có binary.
  - IMC: không có. Xcelium vẫn ghi `cov_work/*.ucd`, chỉ là không có tool để xuất báo cáo.
- **License Cadence:** loại uncounted node-locked. `lmstat` báo `lmgrd is not running` nhưng tool vẫn chạy, nên muốn kiểm license thì phải chạy thử tool.
- **PVS DRC** (`$GPDK/pvs/pvlDRC.rul`, 562 rule) trên `runs/p3p6_u60_multi/results/sa_top_final.gds`: `Total DRC Results : 0`, chạy 45 s.
- **PVS LVS** (`$GPDK/pvs/pvlLVS.rul`) trên cùng layout: `Run Result : MATCH`. Hai bên đều có 251519 device sau reduction, 85364 net, 338 pin. Chạy 98 s, peak 895 MB. Phải sửa L-09, L-10, L-11 mới đạt được kết quả này.

## L-09. LVS: subckt của std cell bị stub Verilog đè lên (đã sửa)

- **Hiện tượng.** PVS LVS báo `MISMATCH`, với `251519 insts vs 52045 insts`. Bên schematic vẫn giữ nguyên cell (ADDFX1 ×2687…) mà không bung ra transistor. Log có `WARNING (NVN-13255): Duplicated cell name 'XOR2XL' is defined in both cdl netlist ... and verilog netlist ...`.
- **Nguyên nhân.** `sa_top_postroute_pg.v` chứa 84 `module` stub cho chính các std cell (chỉ có port, không có nội dung). PVS dùng các stub này thay cho `.SUBCKT` thật trong `gsclib045.cdl`. Đổi thứ tự file (CDL đứng trước) cũng không giải quyết được.
- **Cách sửa.** Dùng awk chỉ giữ lại `module sa_top` để làm schematic LVS, khai báo `schematic_path` cho CDL rồi tới Verilog trong rule file. Với v2, sửa tận gốc bằng cách cho `07_finish` xuất netlist LVS không kèm module của leaf cell.
- **Bằng chứng.** Sau khi sửa, schematic được bung ra transistor (MP/MN khớp với layout).

## L-10. LVS theo hierarchy (`-automatch`): cell mất PMOS (đã sửa bằng compare flat)

- **Hiện tượng.** Với `-automatch`, 12/84 cell mismatch. Ví dụ INVX1: `Layout Inst : ** missing inst ** | Schematic Inst : Mmp0`, `Schematic Pin: VDD` bị thiếu. BUFX2 và SDFFRHQX1 thì `extra pins`.
- **Nguyên nhân.** Khi tách từng cell ra để extract riêng, cell không có NWELL/implant của vùng xung quanh: các lớp này được vẽ ở mức top hoặc hình thành nhờ cell kế bên ghép vào. Vì vậy PMOS không được nhận diện. Đây không phải lỗi của layout.
- **Cách sửa.** Compare flat (bỏ `-automatch`). Block có khoảng 250k device nên chạy flat chỉ mất 98 s.
- **Bằng chứng.** Chạy flat thì MP/MN unmatched = 0, net 85364 : 85364.

## L-11. LVS: filler rỗng trong netlist (đã sửa)

- **Hiện tượng.** Chạy flat vẫn `MISMATCH`, với 251519 : 278488. Bên schematic thừa 26969 instance (FILL1 ×10013, FILL2 ×9195…). Mọi transistor đều đã khớp.
- **Nguyên nhân.** Netlist PG có chứa filler. `.SUBCKT FILL*` trong CDL rỗng, không có device nào, nên phía layout không có gì để so với chúng.
- **Cách sửa.** Thêm `lvs_delete_cell FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64;` vào rule. Rule file chạy được lưu ở `~/s0_tooltest/pvlLVS_sa_top_working.rul`.
- **Bằng chứng.** `251519 insts vs 251519 insts ... -match`, `Run Result : MATCH`.
- **Ghi chú.** Còn 10 cảnh báo `Different labels for net`, ví dụ `c_out[246]`…`c_out[252]` cùng nằm trên một net. Đây không phải short. Các bit cao của bộ tích lũy 32 bit chỉ là bit dấu lặp lại, nên Genus gộp chúng vào một net, và 408 port còn 338 pin khi compare. Hướng xử lý ở v2 là thu `ACC_W` lại cho đúng.

## L-12. Synopsys: biến license trỏ sai server (đã sửa trong script)

- **Hiện tượng.** `vcs`: `Server node is down or not responding`. `pt_shell`: `Checkout of 'PrimeTime' license failed`. `fm_shell`: `License Failure (-96)`.
- **Nguyên nhân.** `~/.bashrc` đặt `SNPSLMD_LICENSE_FILE=27001@<old_license_server>`, mà host này không phân giải được. Server thật (`lmgrd` + `snpslmd`) chạy ngay trên Alma ở port 27080.
- **Cách sửa.** Theo đồng ý của chủ máy, chỉ `export SNPSLMD_LICENSE_FILE=27080@<license_server>` trong script của flow, sau `source ~/.bashrc`. Không sửa `~/.bashrc`.
- **Bằng chứng.** `lmstat -c 27080@<license_server>` báo `license server UP`. vcs/simv/urg/pt_shell/fm_shell/dc_shell đều trả rc=0.

## L-13. RTL v2: `always @(*)` gán hằng số không bao giờ chạy, output thành X (đã sửa)

- **Hiện tượng.** Khi elaborate bằng Xcelium (`MAC_ARCH` 0 và 1), xuất hiện 64 lần `xmelab: *W,STARMT (... sa_pe.v ...): This @* expands to empty list, will never wake up.`
- **Nguyên nhân.** `always @(*) ps_c_out = {ACC_W{1'b0}};` không có tín hiệu nào trong danh sách nhạy, nên khi mô phỏng block này không bao giờ chạy. Kết quả là `ps_c_out` giữ X suốt quá trình mô phỏng, trong khi synthesis vẫn ra hằng 0. Đây là một kiểu lệch giữa RTL sim và netlist.
- **Cách sửa.** Đổi port thành `output wire` và gán bằng `assign ps_c_out = ...;`. Với `MAC_ARCH = 2`, dùng thanh ghi nội `psc_q` rồi `assign`.
- **Bằng chứng.** Elaborate bằng Xcelium cho cả 3 arch: 0 warning. VCS `+lint=all`: chỉ còn `Lint-[UI]` cho `ps_c_in`, vì port này không dùng ở arch 0/1, đúng như thiết kế.

## L-14. Genus: preserve flop đồng bộ CDC trước khi map bị từ chối (đã sửa)

- **Hiện tượng.**
  - `set_db <flop> .preserve true` ngay sau `elaborate` bị lỗi `Cannot preserve unmapped leaf instance. [TUI-210]`.
  - Chuyển sang đặt trên hinst thì bị `Cannot preserve partially mapped hierarchical instance. [TUI-214]`.
  - Đặt `.boundary_opto` trên hinst thì bị `Unrecognized attribute. [TUI-183]`.
- **Nguyên nhân.** Ở Genus 23.1, `preserve` chỉ áp được cho cell đã map. `boundary_opto` là attribute của `module`, không phải của `hinst`. Đã xác nhận bằng `get_db attributes *boundary*`.
- **Cách sửa.**
  - Trước khi synth, đặt `hinst .ungroup_ok false` và `module .boundary_opto false` cho `sa_sync2*` và `sa_rst_sync*`.
  - Sau `syn_map`, đặt `.preserve true` cho các flop `sync_ff*` và `rst_ff*`.
- **Bằng chứng.** Log có `SYNC_HINSTS = 9` và không còn lỗi TUI-*.

## L-15. Genus bỏ qua `set_max_delay -datapath_only` mà vẫn chạy tiếp (đã sửa)

- **Hiện tượng.** `read_sdc` báo `A command argument did not match ... '-datapath_only'. [TUI-64]` và `Could not interpret SDC command. [SDC-202]`. Hai lệnh CDC bị bỏ qua, nhưng `read_sdc` chỉ in `Warning ... [SDC-209]` rồi synthesis vẫn chạy tiếp. Nếu không đọc kỹ log thì các path giữa clk và pclk sẽ bị time như hai clock đồng bộ, và số liệu thu được là sai.
- **Nguyên nhân.** Genus 23.1 không hỗ trợ option `-datapath_only`. Innovus, Tempus và PrimeTime thì có.
- **Cách sửa.**
  - `gen_sdc_v2.sh` thêm biến `SDC_TOOL=genus` để sinh `set_max_delay` không có `-datapath_only`. Khi synth, clock là ideal, nên kết quả tương đương.
  - Bản SDC cho STA vẫn giữ `-datapath_only`.
  - `syn_trial.tcl` báo `error` ngay khi `$::dc::sdc_failed_commands` khác rỗng, để từ giờ không còn constraint nào bị bỏ qua một cách âm thầm.
- **Bằng chứng.** Lần chạy lại không có SDC-202/209. File SDC của Genus có `set_max_delay 3.000 -from [get_clocks clk] -to [get_clocks pclk]`.

## L-16. RTL v2: đường găng trong postproc qua 2 lần synth thử (đã sửa)

- **Hiện tượng.**
  - Trial 1 (arch0, 3.0 ns): slack chỉ còn 3 ps. Đường găng đi từ `u_core_cfg_reg[419]/CK` (trường S của cấu hình) tới `u_core_g_pp[7].u_pp_t_q_reg[49]/D` (P3). Các làn khác giống hệt, ví dụ `cfg_reg[398]` tới `g_pp[6]...t_q_reg[49]`.
  - Trial 2, sau khi sửa trial 1 (arch0, 3.0 ns): slack tăng lên +0.4 ps, nhưng đường găng chuyển sang P4. Nó đi từ `u_core_cfg_reg[419]/CK` tới `u_core_u_outbuf_c_data_reg[255]/D`.
- **Nguyên nhân.** Genus ngừng tối ưu ngay khi slack ≥ 0. Vì vậy slack ≈ 0 chỉ cho biết đây là đường dài nhất, chưa phải giới hạn của nó.
  - Trial 1: bộ giải mã `rnd = S ? 1 << (S-1) : 0` (5 bit) nằm ngay trước bộ cộng 50 bit `t = pl + (ph << 8) + rnd`. Như vậy thời gian giải mã S bị cộng thẳng vào chuỗi carry.
  - Trial 2: sau `r = t >>> S`, mạch cộng ZP trên đủ 51 bit rồi so sánh 51 bit hai lần với `lo` và `hi`. Bộ dịch, bộ cộng và bộ so sánh nối tiếp nhau trong cùng một chu kỳ.
- **Cách sửa.**
  - Trial 1: giải mã `rnd` một lần lúc commit cấu hình, trong `sa_core`. Đó là `rnd_c <= (s_new==0) ? 0 : (31'd1 << (s_new-1))`. Kết quả đưa vào postproc qua port `cfg_rnd[30:0]`. Đường dữ liệu không còn bộ giải mã.
  - Trial 2: thay bằng clamp hẹp, cho kết quả trùng từng bit với `clamp(r + ZP, lo, 127)` trên đủ độ rộng:
    - Nếu r nằm trong [−512, 511] thì cộng ZP trên 11 bit rồi clamp.
    - Nếu r > 511 thì ra 127, vì r + ZP > 383.
    - Nếu r < −512 thì ra lo, vì r + ZP < −385 < lo.
    - Việc kiểm "r có vừa 10 bit không" chỉ là so sánh các bit dấu, chạy song song với bộ cộng 11 bit.
  - Không thêm tầng pipeline nào, latency vẫn là 21 chu kỳ.
- **Bằng chứng.**
  - Smoke 27/27 PASS sau cả 2 lần sửa (3 arch × RDY 100/70/25 × 3 seed, so với golden model).
  - Synth ở 2.4 ns (chặt hơn 20%): WNS clk = 0 cho cả 3 arch. Đường găng của arch0 chuyển sang P2 (`u_core/cfg_reg[383]/CK` tới `u_core/g_pp[6].u_pp/pl_q_reg[34]/D`), tức là khâu nhân `s*M[7:0]`, không còn nằm ở decode hay clamp.

## L-17. SDC v2: giới hạn CDC quá chặt làm pclk trượt −295 ps (đã sửa)

- **Hiện tượng.** Ở trial 2.4 ns, nhóm pclk có WNS −295 ps và TNS −9368.2 ps, giống nhau ở cả 3 arch. Đường găng đi từ `u_core/perf_snap_reg[36]/CK` (domain clk) tới port `PRDATA[4]` (domain pclk). Ở 3.0 ns, cùng đường đó vẫn còn +134 ps.
- **Nguyên nhân.** Bản đầu của `gen_sdc_v2.sh` đặt `set_max_delay` cho cả 2 hướng CDC bằng chu kỳ nhỏ hơn (min(clk, pclk) = 2.4 ns). Đường clk tới PRDATA còn phải trừ output delay của pclk là 2.0 ns (20% của 10 ns), nên chỉ còn 0.4 ns cho flop, mux đọc và buffer. Đây là constraint sai, không phải lỗi thiết kế. Handshake toggle bảo đảm bus quasi-static ổn định ít nhất 2 chu kỳ của domain đích trước khi được lấy mẫu.
- **Cách sửa.** Giới hạn CDC lấy bằng 1 chu kỳ của domain **đích**: clk tới pclk là 10.0 ns, pclk tới clk là 2.4 ns. Bản SDC cho STA vẫn giữ `-datapath_only`.
- **Bằng chứng.** Chạy lại `trial_a0_p2p4` với SDC mới (`set_max_delay 10.0 -from [get_clocks clk] -to [get_clocks pclk]`, `set_max_delay 2.4 -from [get_clocks pclk] -to [get_clocks clk]`). Trong `qor.rpt`:
  - pclk có critical path slack **+4288.0 ps**, clk 0.0 ps, TNS tổng 0.0, 0 violating path.
  - Đường găng pclk giờ là `PADDR[7]` tới `PRDATA[6]` (thuần trong domain pclk). Mọi đường `perf_snap` tới `PRDATA` đều có slack lớn hơn mức này.
  - Area 141468 µm², power 5.99 mW, gần như không đổi so với 141811 µm² ở bản SDC cũ.
- **Ghi chú.** Đường này vẫn là logic tổ hợp trên đường crossing (mux PRDATA đọc thẳng `perf_snap` của domain clk). Tool CDC sẽ cảnh báo. Đề xuất ở S3: chép snapshot sang thanh ghi trong domain PCLK sau khi có ack.

## L-18. Script tổng hợp kết quả synth đọc nhầm chu kỳ thành WNS (đã sửa)

- **Hiện tượng.** Sau khi chạy lại L-17, CSV ghi `wns_clk_ps = 2400.0` và `wns_pclk_ps = 10000.0`, đúng bằng chu kỳ của 2 clock.
- **Nguyên nhân.** `qor.rpt` của Genus 23.1 có bảng `Clock  Period` (`clk 2400.0`, `pclk 10000.0`) đặt **trước** bảng slack theo cost group. Lệnh `awk '$1=="clk" {print $2; exit}'` gặp dòng của bảng chu kỳ trước nên lấy nhầm.
- **Cách sửa.** Chỉ đọc các dòng nằm sau tiêu đề `Path Slack`: `awk '/Path Slack/ {f=1} f && $1=="clk" {print $2; exit}'`. Dòng CSV của run này được sửa lại bằng chính lệnh parse mới, không gõ tay.
- **Bằng chứng.** Parse lại cho ra `wns=0.0 wnsp=4288.0`, khớp với `qor.rpt`. Đã kiểm lại các CSV cũ (`keep_*`): chúng lấy WNS từ `timing_clk.rpt` nên không bị lỗi này. Đọc lại `qor.rpt` cũ cho ra clk 0.0 và pclk −295.4 ở 2.4 ns, clk 0.4 / 0.6 / 0.1 ở 3.0 ns, khớp với bảng bên dưới.
- **Bài học.** Mọi số đưa vào báo cáo cần được đối chiếu với report gốc ít nhất 1 lần. Một con số "đẹp bất thường" (slack bằng đúng chu kỳ) là dấu hiệu parse sai.

## S2: bảng synth thử MAC_ARCH (Genus 23.1, effort high, slow 0.9 V, SVT, không DFT, wireload `<none>`)

| Run | Arch | Chu kỳ | WNS clk (ps) | Cell | Seq | Area (µm²) | Power (mW) | Flop có gating |
|---|---|---|---|---|---|---|---|---|
| trial_a0_p3p0 | 0 | 3.0 | 0 | 49209 | 8499 | 129334 | 4.43 | 99.44% |
| trial_a1_p3p0 | 1 | 3.0 | +1 | 49002 | 9035 | 132700 | 4.54 | 99.48% |
| trial_a2_p3p0 | 2 | 3.0 | 0 | 46083 | 10075 | 136133 | 4.59 | 99.53% |
| trial_a0_p2p4 | 0 | 2.4 | 0 | 59444 | 8761 | 141811 | 5.99 | 98.22% |
| trial_a1_p2p4 | 1 | 2.4 | 0 | 60793 | 9297 | 146666 | 6.28 | 98.32% |
| trial_a2_p2p4 | 2 | 2.4 | 0 | 57962 | 10337 | 150972 | 6.19 | 98.50% |
| trial_a0_p2p4 (SDC mới) | 0 | 2.4 | 0 (pclk +4288) | 59241 | 8761 | 141468 | 5.99 | 98.22% |

- Các dòng 3.0 ns dùng P4 cũ (trước khi sửa clamp hẹp). Các dòng 2.4 ns trước dòng cuối dùng SDC CDC cũ (L-17, pclk −295 ps). Cả hai điều này không ảnh hưởng nhóm clk. Dòng cuối là bản chạy lại xác nhận L-17.
- **Quyết định D3 = arch0.** Cả 3 arch đều đạt timing ở 2.4 ns. Arch1 và arch2 không có thêm slack nào đáng kể (đường PE chỉ hơn +3 ps), trong khi arch0 nhỏ hơn arch2 6.1% area và thấp hơn arch1 4.6% power. Arch2 còn thêm khoảng 1.6k flop carry-save, nên chain scan cũng dài hơn.
- Nguồn số: `synthesis/v2_runs/keep_*/trial_summary.csv` và `reports/qor.rpt`, `power.rpt`, `clock_gating.rpt` của từng run.

## S3: verification và cổng RTL freeze (G1–G8)

- **TB:** SystemVerilog class nhẹ, không dùng UVM, gồm `tb/v2/`: `sa_tb_pkg.sv`, `sa_sva.sv`, `tb_sa_top.sv`, `run_regress.sh`, `run_lint.sh`. Có 13 test, mỗi test chạy 5 seed. Tỉ lệ PCLK/clk ngẫu nhiên trong khoảng 0.3–5 theo seed.
- Lệnh và tool: xem `docs/tools/*.md`. Kế hoạch: xem `docs/VPLAN_v2.md`.

## L-19. Coverage chỉ ra logic chết và counter thừa bit trong RTL (đã sửa)

- **Hiện tượng.** Lần regression đầu (65/65 PASS) cho toggle 93.67% và cond 99.39%.
  - Các điểm không phủ được:
    - `sa_outbuf`: nhánh "skid đầy + push" (`sk_v && in_v`).
    - `sa_bank_ctl`: term `ld_active && ld_bank == a_bank` của `a_bad`.
    - `sa_csr_apb`: `access && !PREADY && bad`.
  - Bit cao không bao giờ lật: `rows_inside[5]`, `inflight0[5]`, `inflight1[5:4]`.
  - Net hằng trong `sa_postproc`: `m_lo/m_hi[41:8]`, `ph_x[7:0]`, `rnd[49:31]`, `hi`.
- **Nguyên nhân.** Đây là các trạng thái mà kiến trúc loại trừ, chứ không phải TB thiếu:
  - `en_q` dựa vào số entry còn trong outbuf, nên skid đầy thì `en_q = 0` và không có push.
  - Load đang chạy đã xóa `loaded[ld_bank]` từ hàng đầu tiên.
  - `bad` thì `needs_cmd = 0`, nên `PREADY = 1`.
  - Tối đa có 20 hàng giữa lúc nhận và outbuf, và 16 hàng giữa lúc nhận và lúc giảm counter ở PE(7,7).
- **Cách sửa (RTL):**
  - `sa_outbuf`: bỏ nhánh chết. Bỏ port `overflow`, bất biến giờ kiểm bằng SVA `OB_SK`.
  - `a_bad = a_fire && (!loaded[a_bank] || (w_fire && w_bank == a_bank))`, có SVA `BK_LD`.
  - `PSLVERR = access && bad`.
  - `rows_inside` 6→5 bit, `sa_bank_ctl CW` 6→5, có SVA `RI_MAX` (≤ 20) và `BK_MAX` (≤ 16). Cover `rows_inside == 20` và `inflight == 16` đều trúng.
  - `sa_postproc`: hằng được viết thẳng trong biểu thức, không còn wire hằng.
- **Cách sửa (TB),** cho những phần là lỗ thật của TB:
  - `CTRL.enable` bật tắt giữa traffic (trước đó chưa test nào cho `enable = 0` khi core đang busy).
  - `a_bank`/`w_bank` ngẫu nhiên khi valid = 0.
  - Địa chỉ không chẵn 4.
  - Counter perf được nạp sẵn gần 2³² để kiểm wrap.
  - Mỗi cột đều đi qua đủ S = 0..31.
  - Tile 24 hàng liên tiếp.
- **Bằng chứng:** xem bảng coverage S3 bên dưới. Mọi assertion mới đều không fail trên 65 lần chạy.

## L-20. CDC: logic tổ hợp và divergence trên đường crossing (Conformal CDC, đã sửa)

- **Hiện tượng.** Lần chạy `cdc_def_rs` đầu tiên:
  - `cdc_clk->pclk`: 6 Fail / 170, kiểu `u_core/rows_inside_reg[*]` và `u_outbuf/c_valid_reg` tới `u_csr/u_sync_busy/sync_ff1_reg`, lỗi `cdc_path_logic_type_check : LOGIC`.
  - `cdc_pclk->clk`: 1602 Fail / 1999:
    - `u_csr/scale_reg` tới `g_pp[*].rnd_c_reg` (1240, LOGIC + MULTIPLE).
    - `u_csr/scale_reg` tới `cfg_reg` (40, MULTIPLE).
    - `u_csr/cmd_op_reg` tới các counter perf, `perf_snap` và `err` (322).
- **Nguyên nhân.**
  1. `busy = !idle || c_valid` là logic tổ hợp (so sánh 5 bit rồi OR) đi thẳng vào flop đồng bộ đầu tiên. Glitch có thể bị bắt lại thành một xung busy giả ở STATUS.
  2. `rnd_c` giải mã trực tiếp từ bus shadow (`cfg_shadow_a`) của domain PCLK. Như vậy có logic trên đường crossing, và trường S vừa vào `cfg` vừa vào bộ giải mã, gây divergence.
  3. `cmd_op_a` được dùng tổ hợp ở hơn 200 flop. Đó là logic trên đường crossing, có fanout lớn.
- **Cách sửa (`sa_core`):**
  1. Register `busy` trong domain clk (`busy_q`) trước khi cho qua crossing. Counter perf vẫn dùng `busy_c` tổ hợp.
  2. `rnd_c` giải mã từ S **active** (`cfg`, domain clk), với enable là `cfg_apply_q`, tức một chu kỳ sau commit. Hàng đầu tiên dùng tới nó còn cách ít nhất 19 chu kỳ.
  3. `cmd_op_a` được chốt một lần vào `cmd_q` bằng mux có enable là request đã đồng bộ. Lệnh chạy ở chu kỳ sau (`cmd_go`), ack toggle trên cùng cạnh đó. `err_clr`, `do_clear` và `do_snap` chỉ đọc `cmd_q`.
- **Bằng chứng.**
  - Chạy lại CCD: `cdc_clk->pclk` **165/165 Pass**, `cdc_pclk->clk` **441/441 Pass**.
  - Phần còn lại (convergence và RDC sang datapath không reset) đã review, có waiver W1–W3 (`ccd/CDC_REVIEW.md`).
  - Regression 65/65 PASS sau khi sửa.

## L-21. TB: biến khai báo có initializer trong `always` chỉ được gán một lần (đã sửa)

- **Hiện tượng.** `t_smoke` timeout, `exp_q=1 sent=1 got=1`. Hàng đã ra nhưng hàng đợi expected không giảm.
- **Nguyên nhân.** `exp_row_t e = exp_q.pop_front();` nằm trong block của `always`, nên mặc định là biến static. Initializer chỉ chạy một lần lúc time 0, chứ không chạy ở mỗi lần block thực thi. Vì vậy `pop_front()` không bao giờ được gọi lúc chạy. Lỗi tương tự ở `int k = $urandom_range(...)` trong C sink.
- **Cách sửa.** Tách khai báo và gán. Kiểm lại mọi khai báo có initializer: phần còn lại đều nằm trong task/function `automatic`.
- **Bằng chứng.** `t_smoke` PASS. Xcelium báo `*W,VARIST` cho đúng mẫu này, nên ghi chú để sau dùng warning đó để soát.

## L-22. License: các feature Synopsys không có (giới hạn của môi trường, đã đổi cách làm)

- **Hiện tượng.**
  - `simv -cm_tgl mda` và `-cm_noconst`: `Failed to obtain license VCS-ELITE-RUNTIME/VCSMXRuntime_Net`.
  - `vcs -xprop=tmerge`: `Failed to obtain license VCS-ELITE-COMPILE/VCSMXCompiler_Net/VT_VCS_XProp`.
  - SpyGlass `cdc_verify_struct`, `cdc_verify`, `rdc_verify_struct`: `Ac_license01 ... not run due to unavailability of Advanced_CDC license feature`. Các rule bị bỏ là Ac_sync/unsync/conv/glitch/cdc01a, Ar_resetcross.
  - `SNPSLMD_LICENSE_FILE` trong `~/.bashrc` (27001@<old_license_server>) đã down (L-12). Script dùng 27080@<license_server>.
- **Cách làm thay.**
  - Toggle coverage chạy không có `mda`/`noconst`. Net hằng được bỏ khỏi RTL (L-19).
  - X-prop dùng Xcelium `-xprop F` (FOX). Log có `This snapshot is X-propagation enabled.` Mọi block RTL được báo `FOX Mode Enabled`, block bị tắt chỉ là của TB.
  - CDC cấu trúc dùng Conformal Constraint Designer (`Conformal_Cnstrnt_Dsgnr_L_LL`). SpyGlass chỉ dùng cho lint.
- **Bằng chứng:** các log trong `tb/v2/work/logs`, `~/s3_xprop/logs` và `spyglass/work/sg_*.log`.

## L-23. Genus: lệnh preserve flop đồng bộ không khớp flop nào, có từ S2 (đã sửa)

- **Hiện tượng.** Trong log G5 lần 1 và cả log synth thử S2 (`trial_a0_p2p4`) đều có `SYNC_FLOPS_PRESERVED = 0`. L-14 chỉ kiểm `SYNC_HINSTS = 9`, nên không phát hiện ra.
- **Nguyên nhân.** `get_db insts -if {.name == sync_ff*}`: trong Genus 23.1, `.name` của inst là đường dẫn đầy đủ (ví dụ `u_core/u_sync_enable/sync_ff1_reg[0]`), nên pattern không bao giờ khớp. Các flop đồng bộ ở S2 chỉ được giữ nhờ `ungroup_ok false` và `boundary_opto false` trên hinst, chưa bao giờ có `.preserve`.
- **Cách sửa.** Dùng `.is_flop && (.base_name == sync_ff* || .base_name == rst_ff*)`, và báo `error` nếu danh sách rỗng.
- **Bằng chứng.** Log G5 lần 2 và 3 có `SYNC_FLOPS_PRESERVED = 20`: 7 bộ `sa_sync2` (gồm 6 bộ 1 bit và 1 bộ 2 bit, tổng 16 flop) cộng 2 `sa_rst_sync` × 2 flop.

## L-24. Genus DFT: cổng AND reset chéo làm 1848 flop bị loại khỏi scan (đã sửa)

- **Hiện tượng.**
  - G5 lần 1: `check_dft_rules` báo `internal or gated async signal in module 'sa_top', net 'rst_any_n', inst/pin 'g11/Y' [ASYNC-04]`, fanin là `rst_n` và `PRESETn`. Có 1848 flop fail, chỉ 78% flop vào được scan. Không tạo được chain PCLK, vì mọi flop của domain PCLK đều có reset.
  - G5 lần 2: 85 vi phạm `async signal driven to a constant active value, possibly due to a polarity conflict [ASYNC-02]`.
- **Nguyên nhân.**
  1. `rst_any_n = rst_n & PRESETn` là reset sinh ra từ logic nội bộ (theo quyết định reset chéo ở S3). Genus không coi nó là điều khiển được nếu không biết giá trị của hai pin trong lúc test.
  2. `-active` của `define_test_signal` là giá trị tín hiệu giữ trong test mode. Lần 2 đặt `low`, tức là giữ reset ở mức assert.
- **Cách sửa** (phía tool, RTL không đổi): `define_test_signal -function async_set_reset -active high` cho `rst_n` và `PRESETn`. ATPG ở S4 phải giữ hai pin này ở 1 trong lúc shift và capture.
- **Bằng chứng.** G5 lần 3, `check_dft_rules` trước synth, sau map và cuối: `Total number of DFT violations: 0`, 8756/8756 flop scannable (tclk 8139, tpclk 617), 9 chain.

## L-25. LEC: dofile tự viết so theo tên không khớp với flop đã gộp (đã sửa bằng dofile của Genus)

- **Hiện tượng.** Lần chạy đầu bằng `equivalence_checking/v2/run_lec_v2.sh` (dofile tự viết, map theo tên) báo `Compare Results: FAIL:NONEQ`.
  - 7694 điểm Equivalent, 1356 DFF Non-equivalent.
  - Bên golden có 154 DFF not-mapped, đều là `u_core/g_skew[*].g_delay.sr_v_reg` và `sr_b_reg`.
- **Nguyên nhân.** Genus gộp các flop tương đương (`Equivalent sequential instances have been merged. [GLO-42]`, 40 lần). Các thanh ghi dịch `sr_v`/`sr_b` của những hàng skew khác nhau cùng được nạp từ `a_v_q`/`a_bank_q` với cùng enable, nên có cùng giá trị ở cùng tầng.
  - Bên revised còn 1 flop, bên golden vẫn còn nhiều flop. Map theo tên thì thiếu cặp, nên tầng sau bị so với input tự do và báo non-equivalent.
  - Đây không phải lỗi thiết kế, mà là lỗi của dofile.
- **Cách sửa.**
  - Trong `syn_dft.tcl`, `write_do_lec -golden_design rtl -revised_design outputs/sa_top_v2_dft.v` sinh ra `outputs/rtl_to_final.do`. Đây là dofile ghép 2 bước: RTL → `fv_map` (so theo hierarchy, dùng tên RTL) và `fv_map` → netlist (so flat). Dofile này dùng `set_mapping_method -sensitive`, datapath solver flowgraph và thông tin implementation trong `fv/sa_top`.
  - `define_test_signal -lec_value`: `test_mode` = 0, `scan_en` = auto (0), `rst_n`/`PRESETn` = `no_value` để vẫn kiểm logic reset.
  - Bỏ `scan_out_*` khỏi so sánh.
- **Bằng chứng** (`equivalence_checking/v2/work/rtl_to_final.console`, 1013 s):
  - `fv_map` → netlist: 9050/9050 Equivalent (294 PO, 8756 DFF), `Not-mapped DFF/DLAT is detected: no`.
  - RTL → `fv_map`: `Hierarchical Comparison PASS`, `Total Equivalent modules = 78`.
  - Kết luận của dofile: `LEC Comparison PASS`, `Flatten Comparison PASS`, `Hierarchical Comparison PASS`.

## L-26. Genus: 2.4 ns chỉ đạt khi không tính dây; bật PLE thì trượt −873 ps (đã sửa bằng cách chọn lại chu kỳ = 3.4 ns)

- **Hiện tượng.** G6 (`dft_p2p4`, không PLE) đạt 2.4 ns với WNS 0, diện tích 170121 µm². Chạy lại cùng RTL và cùng SDC, chỉ bật PLE: `CLK_PERIOD=2.4 PLE=1 RUN_TAG=s4a_p2p4 bash synthesis/v2/run_syn_dft.sh`.
  - `report_qor`: `clk -872.7 -1135160.3 1793` (WNS, TNS, số đường vi phạm).
  - Diện tích cell 272740 µm² (+60%), công suất 24.30 mW (so với 7.70 mW).
  - Ở 2.2 ns và 2.0 ns còn tệ hơn: −1036.4 ps và −1234.7 ps.
- **Nguyên nhân.** G6 dùng mô hình không có dây. Tải trên một net fanout-1 chỉ là cap của pin, khoảng 0.4 fF (`dft_p2p4/reports/timing_clk.rpt`). Khi có PLE (`read_physical -lefs` + `qrc_tech_file` rcworst), tải lên khoảng 3.7 fF (`s4a_p2p4/reports/timing_clk.rpt`). Đường găng dài khoảng 17 tầng nên chậm thêm khoảng 870 ps.
  - Vi phạm phân bố đều trên cả thiết kế, không riêng một khối. Đếm bằng `read_db` rồi lọc pin D có `.slack < 0`: postproc 577, PE 704, outbuf 512 endpoint.
  - Đường xấu nhất: bộ nhân P2 33×9 trong postproc −872 ps, clamp P4 vào outbuf −872 ps, MAC trong PE −771 ps. Vì vậy không thể sửa bằng multicycle trên `cfg_reg` (quasi-static).
  - Diện tích tăng là thật, không phải do cách tính: LEF `SIZE 5 BY 1.71` = lib `area : 8.55` (SDFFHQX1). Genus upsize để cố đóng timing (logic 95103 lên 178880 µm²).
  - Kết luận: G6 đạt 2.4 ns là một kết quả lạc quan, không dùng được cho PnR.
- **Cách sửa.** Giữ nguyên RTL (freeze). Quét PLE ở 2.8 / 3.0 / 3.2 / 3.4 / 3.6 ns và chọn chu kỳ nhỏ nhất đạt timing. Chu kỳ chốt là 3.4 ns, được người dùng đồng ý ngày 2026-12-23.
  - Cách không dùng: thêm tầng pipeline cho bộ nhân PE và postproc. Cách này phải mở freeze và chạy lại G1–G8.
- **Bằng chứng** (`synthesis/v2_runs/s4a_p*/reports/qor.rpt`, `area.rpt`, `power.rpt`):

  | Chu kỳ | 2.8 | 3.0 | 3.2 | **3.4** | 3.6 |
  |---|---|---|---|---|---|
  | WNS clk (ps) | −420.5 | −231.3 | −47.2 | **0** | 0 |
  | Diện tích cell (µm²) | 274787 | 277722 | 248547 | **209036** | 204794 |
  | Công suất (mW) | 20.73 | 19.60 | 16.09 | **12.85** | 11.18 |

  WNS 0 nghĩa là Genus dừng khi chạm 0, chưa phải margin thật. Margin cho CTS và route sẽ được đo ở PnR.

## L-27. GLS: probe `do_clear` dựng từ tên net `cmd_q[0]` bị đảo cực tính, `t_perf` fail (đã sửa trong TB)

- **Hiện tượng.** GLS lần 1 (`RUN_TAG=s4a_p3p4 SEEDS="1 2 3" bash tb/v2/run_gls.sh`) cho kết quả `PASS 36 / 39`. `t_perf` fail cả 3 seed (37/42/34 lỗi), ví dụ `ERROR 2173000 during traffic PERF[0]: read 0x064 = 0x0000018a expected 0x000000b0`. Các test khác, kể cả `t_clk_ratio` (chỉ snapshot 1 lần), đều PASS.
- **Nguyên nhân.** Trong netlist, net mang tên `cmd_q[0]` nối vào chân **QN** của `\cmd_q_reg[0]`; giá trị thật ở chân Q, tức net `n_642`:
  `SDFFRXL \cmd_q_reg[0] (... .D (cmd_op_a[0]), ... .Q (n_642), .QN (cmd_q[0]));`
  Genus giữ tên net nhưng đổi cực tính. Probe `do_clear = cmd_go & cmd_q[0]` vì vậy bằng 1 ở lệnh snapshot, không phải lệnh clear. Model perf trong TB bị xóa sau mỗi snapshot, nên giá trị mong đợi nhỏ hơn phần cứng. Phần cứng không sai (LEC PASS, GLS chức năng PASS).
- **Cách sửa.** Ở nhánh `GLS` của `tb/v2/tb_sa_top.sv`, đọc bit flop qua chân Q của instance: `dut.u_core.cmd_go & dut.u_core.\cmd_q_reg[0] .Q`. Đã kiểm lại cực tính các probe khác: `rows_inside[0..4]`, `cmd_q[1..3]`, `cmd_go` nối chân Q; `busy_c`, `cfg_apply`, `do_snap` là output cổng cùng tên với RTL.
- **Bằng chứng.** `TESTS="t_perf t_clk_ratio" SEEDS="1 2 3"` cho 6/6 PASS. Chạy lại đủ bộ: `tb/v2/work_gls/s4a_p3p4/summary.txt` có `PASS 39 / 39`.

## L-28. Genus `read_tcf`: sai tên instance trong TCF, báo cáo công suất lặng lẽ quay về vectorless (đã sửa)

- **Hiện tượng.** `read_tcf -tcf_instance tb_sa_top.dut <tcf>` báo `Error : STIM-1003 [StimError] No signals are monitored, this could be because of wrong dut_instance or wrong stimulus file.` Script vẫn chạy tiếp, `report_power` dùng `-mode : vectorless` và ra 12.85 mW, giống hệt bản không có TCF.
- **Nguyên nhân.** `dumptcf -scope tb_sa_top.dut` ghi instance gốc thành `instance("dut")`, không giữ đường dẫn TB.
- **Cách sửa.** Dùng `TCF_INST=dut`. Sau mỗi lần chạy phải kiểm log có `STIM-0001 Found top instance /dut` và `-mode : lp_asserted`, không chỉ nhìn con số.
- **Bằng chứng.** `logs/power_console.log` (chạy lại) có `Found top instance /dut`. Công suất `t_rand_gemm` đổi từ 12.85 mW (vectorless) xuống 3.64 mW (TCF).

## L-29. Innovus 23.1 không nhận `set_max_delay -datapath_only`, ràng buộc CDC bị bỏ qua mà flow vẫn chạy tiếp (đã sửa)

- **Hiện tượng.** Stage 01 lần đầu (`RUN_TAG=p3p4_u60 bash physical_design/v2/run_pnr_v2.sh 01 02`) vẫn in `STAGE_01_INIT_DONE`, nhưng log có:
  `**ERROR: (TCLCMD-1313): Unsupported extra argument '-datapath_only' in command 'set_max_delay'. ... (File .../sa_top_v2_func.sdc, Line 13)` (và Line 14), cùng dòng `Reading of timing constraints file ... completed, with 0 Warnings and 2 Errors.`
- **Nguyên nhân.** `gen_sdc_v2.sh` giả định Innovus/Tempus hiểu `-datapath_only`, như PrimeTime. `help set_max_delay` trong Innovus 23.1 không có option này. Lệnh bị bỏ, nên hai đường CDC clk↔pclk không còn giới hạn max delay. Driver v1 chỉ kiểm `STAGE_xx_DONE` nên không bắt được lỗi.
- **Cách sửa.**
  - `gen_sdc_v2.sh` có thêm `SDC_TOOL=innovus`. Biến thể này ghi `set_max_delay <T> -ignore_clock_latency -from [get_clocks A] -to [get_clocks B]` (`help`: "Defines path as combinational w/o clock latency"), kèm `set_false_path -hold` theo cả hai chiều để bỏ hold check, tương đương phần `-datapath_only` làm ngầm.
  - `run_pnr_v2.sh` gọi gen với `SDC_TOOL=innovus`, và **fail stage nếu log có bất kỳ `**ERROR` nào**.
  - `01_init.tcl` có thêm 2 report CDC (`report_timing -from [get_clocks clk] -to [get_clocks pclk]` và chiều ngược lại).
- **Bằng chứng** (`physical_design/v2_runs/p3p4_u60/logs/01_init.log1`): không còn `**ERROR`. `reports/init/cdc_clk_to_pclk.rpt`: `MET (9.506 ns) Path Delay Check`, `Required Time:= 9.815`. `cdc_pclk_to_clk.rpt`: `MET (2.895 ns)`, `Required Time:= 3.194`.

## L-30. Driver PnR v2 bị `flow_config.sh` (v1) ghi đè `SYN_TAG` và `CLK_PERIOD` (đã sửa)

- **Hiện tượng.** Lần 1: `netlist not found in .../synthesis/v2_runs/p3p4_u60/outputs`. Lần 2: `*** s4a_p3p4 was synthesized for 3.4\n10.0 ns, not 5.0 ns`.
- **Nguyên nhân.**
  - `flow_config.sh` đặt `SYN_TAG=${SYN_TAG:-$RUN_TAG}` và `CLK_PERIOD` mặc định 5.0. Driver lại đặt giá trị mặc định của v2 **sau khi** source file này.
  - Lệnh `grep -m1 -oE 'CLK_PERIOD=...'` bắt cả `PCLK_PERIOD=10.0` trên cùng dòng header SDC.
- **Cách sửa.** Lưu `SYN_TAG`/`CLK_PERIOD` của người gọi (mặc định `s4a_p3p4` / 3.4) trước khi source `flow_config.sh`, rồi export lại. Đọc chu kỳ synth bằng `sed -n 's/^# CLK_PERIOD=\([0-9.]*\) .*/\1/p'`.
- **Bằng chứng.** Dòng đầu của lần chạy 3: `=== run dir .../v2_runs/p3p4_u60  (period 3.4 ns, pclk 10.0 ns, util 0.60, syn s4a_p3p4)`. 01 và 02 đều DONE.

## L-31. Floorplan: thứ tự bit của bus `a_data` / `c_data` ngược với vị trí hàng/cột của mảng (đã sửa)

- **Hiện tượng.** Theo `pins.txt` (dump sau lần chạy stage 02 đầu tiên) và `pins_ana.py`:
  - `a_data` bit 0 (hàng 0) nằm ở **dưới** cạnh trái, trong khi hàng 0 của mảng ở trên (partial sum chảy xuống dưới).
  - `c_data` bit 0 (cột 0) nằm ở **phải** cạnh dưới, còn `w_data` bit 0 (cột 0) ở trái cạnh trên. Hai bus của cùng một cột bị đặt đối xứng gương.
- **Nguyên nhân.** `edit_pin -spread_direction clockwise` đặt list theo chiều kim đồng hồ quanh die: cạnh trái từ dưới lên, cạnh trên từ trái sang, cạnh dưới từ phải sang. Script truyền list `by_index` (bit 0 đứng đầu) cho cả bốn cạnh mà không tính tới chiều này.
- **Cách sửa.** Trong `02_floorplan.tcl`, list cạnh trái và cạnh dưới được đảo bằng `lreverse [by_index ...]`, có comment giải thích chiều clockwise. Cạnh trên và cạnh phải giữ nguyên. Chạy lại stage 02 bằng `RUN_TAG=p3p4_u60 bash physical_design/v2/run_pnr_v2.sh 02`.
- **Bằng chứng.**
  - `pins_ana.py` trên `reports/fp_review/opt/pins.txt`:
    - `BUS a_data: 64 bits, bit0 at 532.86, bit63 at 89.97, monotonic decreasing`: bit 0 nằm ở trên.
    - `BUS w_data: ... bit0 at 56.90` và `BUS c_data: ... bit0 at 44.50`: cả hai đều có bit 0 bên trái, tăng dần.
  - `place_opt_design` thử: eGR wirelength H từ 4.214e5 xuống 4.053e5 µm, V từ 5.339e5 xuống 5.260e5 µm. WNS từ −0.004 thành −0.007 ns (chênh 3 ps). Chi tiết ở `docs/tools/innovus.md`, mục "S5b review".

## L-32. Sau `place_opt_design` vẫn còn cell overlap, chỉ `check_place` mới phát hiện (đã xử lý)

- **Hiện tượng.**
  - `check_place` ngay sau `place_opt_design` báo `Overlapping with other instance: 1354` ở lần chạy thử 1, và `1525` ở lần 2 (pin theo L-31). Cả hai lần đều có `Number of Unplaced Instances = 0`.
  - Inst overlap chủ yếu là buffer/inverter do opt chèn vào: `FE_OFC*_scan_en`, `FE_OFC*_PRDATA_*`, `FE_OFC*_c_data_*`, `FE_OFC*_irq`.
  - Log lần 1 có `**WARN: (IMPOPT-7329): Skipping place_detail due to user configuration.` ngay sau `End: GigaOpt postEco DRV Optimization`. Lần 2 không có warning này nhưng vẫn còn overlap.
  - v1 cũng gặp: `physical_design/logs/04_place.log` có IMPOPT-7329, và `check_place` ở stage 04 báo 519 overlap.
- **Nguyên nhân, theo những gì quan sát được.**
  - `place_detail` nội bộ cuối cùng của `place_opt_design` chạy trước các bước TNS opt, reclaim và postEco DRV.
  - Các bước đó chèn và resize cell ở chế độ không legal: dòng GigaOpt Checkpoint trong log có `-nonLegal` và `-nonLegalPlaceEcoBumpRecoveryInTNSOpt`. Sau đó không còn bước legalize nào.
  - Không tìm thấy attribute người dùng nào gây ra việc này. Script chỉ đặt dont_use và OCV/CPPR. `get_db attributes *opt*place*` chỉ trả về `place_opt_post_place_tcl` (rỗng) và `place_opt_run_global_place = full`.
- **Cách xử lý.** Sau `place_opt_design` chạy `check_place`, rồi `place_detail`, rồi `check_place` lần nữa làm cổng kiểm. Đã áp dụng trong `fp_trial_opt.tcl`; stage 04 của v2 sẽ làm giống vậy, và stage fail nếu lần `check_place` thứ hai còn vi phạm.
- **Bằng chứng.**
  - Lần 1, chạy `fp_legal_chk.tcl` trên `results/trial_placeopt.enc`:
    - `Detail placement moves 1406 insts, mean move: 0.49 um, max move: 3.91 um`.
    - `check_place_after.rpt` không còn vi phạm.
    - `time_design -pre_cts`: WNS vẫn −0.004 ns, DRV 0.
  - Lần 2: `moves 1567 insts, mean move: 0.52 um, max move: 3.11 um`. `check_place_legal.rpt` không còn vi phạm.

## L-33. Stage 04: report lỗi ở cuối script làm mất kết quả placement 15 phút (đã sửa)

- **Hiện tượng.** Lần chạy 1 của `04_place.tcl` (`logs/04_place.log`, nay lưu thành `04_place_run1.log`) đã place xong và qua cổng kiểm (`CHECK_PLACE_FINAL = 0`), nhưng driver báo `*** 04_place FAILED` với các lỗi:
  - `**ERROR: (TCLCMD-1130): The '-late' and '-early' options to the report_timing_summary command can only be specified together when the timing system is in simultaneous setup and hold mode.`
  - `**ERROR: (TCLCMD-1045): 'removal' checks can only be reported in 'hold' analysis mode, or simultaneous setup/hold analysis mode.`
  - Tiếp theo là `IMPSE-110 ... line 76: errors out`. `write_db` nằm cuối script nên `sa_04_place.enc` không được ghi.
- **Nguyên nhân.**
  - `report_timing_summary -checks {setup hold}` và `report_timing -check_type removal` cần simultaneous setup/hold mode, trong khi session đang ở setup mode sau `time_design`.
  - `write_db` đặt sau toàn bộ report, nên một lỗi report làm mất kết quả của `place_opt_design`.
- **Cách sửa.**
  - `write_db $DB(place)` được chuyển lên ngay sau cổng `check_place`. Các report sau đó không thay đổi design.
  - `report_timing_summary` chỉ dùng `-checks {setup}`. Hold theo từng view lấy từ `time_design -pre_cts -hold` (`timing/sa_place_hold.summary.gz`).
  - Bỏ report removal ở stage 04. Removal kiểm lại sau CTS.
  - Script cũng bỏ `get_db scan_chains`, vì lệnh này trả về 0 dù `trace_scan` báo 9 chain; số chain lấy từ `trace_scan`.
- **Bằng chứng.** Lần chạy 2 (`logs/04_place.log1`): `stage04 rc=0`, `STAGE_04_PLACE_DONE`, không có `**ERROR`, `results/sa_04_place.enc` đã được ghi.

## L-34. CTS: spec ghi ra file nhưng không được nạp, và removal không báo được sau `time_design -hold` (đã sửa)

- **Hiện tượng.**
  - Cấu hình B (`logs/05_cts.log1`) báo `**ERROR: (IMPCCOPT-2004): Cannot run 'create_flexible_htree ...' as no clock trees are defined.` Ngay trước đó `create_clock_tree_spec -out_file reports/cts_B/clock_tree.spec` báo `Wrote: ...clock_tree.spec`. Các dòng `SKEW_GROUP` / `CLOCK_TREE` của script đều rỗng.
  - Cấu hình A (`logs/05_cts.log`) chạy xong CTS và opt, nhưng `report_timing -check_type removal` báo `**ERROR: (TCLCMD-1045): 'removal' checks can only be reported in 'hold' analysis mode, or simultaneous setup/hold analysis mode.`, dù đã đặt ngay sau `time_design -post_cts -hold`.
- **Nguyên nhân.**
  - Khi có `-out_file`, `create_clock_tree_spec` chỉ ghi file, không tạo clock tree hay skew group trong DB. RAK CCOpt ch02 có bước `source ccopt.spec` sau đó. Ở A lỗi không lộ ra vì `clock_opt_design` tự tạo spec khi chưa có.
  - `time_design -hold` không để session ở hold mode sau khi chạy xong.
- **Cách sửa.**
  - Trong `05_cts.tcl`, thêm `source reports/cts_<CFG>/clock_tree.spec` ngay sau `create_clock_tree_spec`.
  - Ở cuối script, chỉ để report, chạy `set_db timing_enable_simultaneous_setup_hold_mode true` trước `report_timing -check_type removal`. Đây chính là attribute mà thông báo `TCLCMD-1130` gợi ý.
  - Chạy lại cả A và B; report của lần 1 lưu ở `reports/cts_A_run1`.
- **Bằng chứng.**
  - `logs/05_cts.log2` (A) và `logs/05_cts.log3` (B) đều có `STAGE_05_CTS_DONE` và 0 `**ERROR`.
  - Cả hai có `SKEW_GROUP clk/FUNC_MODE`, `pclk/FUNC_MODE`, `sclk/SCAN_MODE`, `spclk/SCAN_MODE` và `CLOCK_TREE clk`, `pclk`.
  - `reports/cts_A/removal.rpt`: `MET (0.004 ns) Removal Check with Pin u_csr/irq_reg/CK->RN`.

## L-35. Route: DRC trên net clock do opt sau CTS dời cell, detail router không sửa (đã sửa)

- **Hiện tượng.** Lần route đầu (run `p3p4_u60_mvt_l36`, `logs/06_route.log`): `check_drc` báo `Total Violations : 1081 Viols.` sau `route_detail` và `1194` sau `opt_design -post_route`. Phân loại: 592 SHORT, 367 SPACING, 209 MAR, 19 EndOfLine, 7 NSMETAL; 1173 lỗi ở Metal1. Trong 1194 lỗi có 1174 lỗi trên net clock (`CTS_*`, `rc_gclk_*`), ví dụ `SHORT: ( Metal Short ) Regular Wire of Net u_core/u_array/rc_gclk_178 & Blockage of Cell u_core/u_array/g_row[0].g_col[7].u_pe/p_q_reg[14] ( Metal1 )`. Detail router dừng ở khoảng 1050 vi phạm sau nhiều vòng (`# number of violations = 1050`).
- **Nguyên nhân.** Lúc kết thúc CTS, route clock sạch (`05_cts.log2`: `number of violations = 0`). Sau đó opt post-CTS (useful skew) và vòng hold (thêm 1720 buffer) dời và chèn cell vào dưới dây clock đã route. `check_drc` trên từng DB đếm vi phạm "net clock chạm cell" như sau: 102 (`sa_05_cts_A`), 274 (sau 05h), 798 (sau `globalRoute`), 819 (sau `route_detail`). Detail router không sửa các net clock đã được CTS route.
- **Cách sửa** (`06_route.tcl`).
  - Đầu stage: `check_drc -ignore_trial_route` (chỉ kiểm dây thật, bỏ qua dây eGR của signal), rồi `route_design -clock_eco`, rồi kiểm lại. Đây là cổng kiểm: stage fail nếu DRC của clock net khác 0.
  - Sau `opt_design -post_route -setup -hold`: chạy `route_eco -fix_drc` (v1 làm tương tự bằng `ecoRoute -fix_drc`).
  - Cổng kiểm cuối stage: DRC = 0, open (IMPVFC-92/96) = 0, antenna = 0.
- **Bằng chứng** (run `p3p4_u60_mvt`, `logs/06_route.log`): `CLOCK_DRC_BEFORE = 1113`, `CLOCK_DRC_AFTER = 0`. `reports/route/06c/drc.rpt`: `No DRC violations were found`. `connectivity.rpt`: `Found no problems or warnings.` (`ROUTE_GATE drc=0 opens=0`).

## L-36. Multi-Vt: 3 thư viện cùng tên `slow_vdd1v0`, `set_driving_cell BUFX2` bị bỏ sau `read_db` (đã sửa)

- **Hiện tượng.** Ở run multi-Vt đầu tiên (`p3p4_u60_mvt_l36`), mọi stage từ 02 trở đi đều có `**WARN: (IMPCTE-285): Could not locate cell BUFX2 in library slow_vdd1v0.` và `**WARN: (IMPCTE-290): Could not locate cell BUFX2 in any library for view SCAN_SETUP_VIEW.` (22–44 lần mỗi log). Riêng stage 01 không có. Đây chỉ là warning nên driver không bắt.
- **Nguyên nhân.** `gsclib045`, `gsclib045_lvt` và `gsclib045_hvt` đều khai báo `library (slow_vdd1v0)` / `library (fast_vdd1v0)`. Ở stage 01, SDC được đọc khi cả 3 lib đang mở nên tìm được `BUFX2`. Từ `read_db` trở đi, tên `slow_vdd1v0` trỏ vào một lib LVT/HVT, nơi chỉ có `BUFX2LVT`/`BUFX2HVT`. `set_driving_cell -lib_cell BUFX2 -pin Y [all_inputs]` vì vậy bị bỏ ở các view báo lỗi, tức input mất ràng buộc driving cell từ stage 02 đến 06. Rủi ro tên trùng đã được nhận ra khi nạp lib, nhưng lúc đó chỉ kiểm log stage 01.
- **Cách sửa.**
  - Thêm `physical_design/v2/make_mvt_libs.sh`, chạy ở stage 01 khi `VT=multi`. Script đọc lib LVT/HVT trong PDK (không sửa `~/PDK`), ghi bản sao vào `physical_design/v2_libs/` (gitignored) với library đổi tên thành `slow_vdd1v0_lvt`, `fast_vdd1v0_lvt`, `slow_vdd1v0_hvt`, `fast_vdd1v0_hvt`. Script kiểm mỗi bản sao chỉ khác bản gốc đúng 2 dòng `diff` (dòng `library (...)`).
  - `mmmc.tcl` dùng các bản sao này.
  - `run_pnr_v2.sh` fail stage khi log có dòng `**WARN: (IMPCTE-285)` hoặc `(IMPCTE-290)`. Lần đầu grep khớp nhầm comment trong `mmmc.tcl` được log in lại (`@file 24: ... IMPCTE-285 ...`), nên grep giờ chỉ khớp dòng bắt đầu bằng `**WARN:`.
  - Chạy lại toàn bộ multi-Vt từ 01 đến 06 vào `p3p4_u60_mvt`. Run cũ giữ ở `p3p4_u60_mvt_l36`.
  - Số liệu multi-Vt và CTS A/B trong commit `21064b5` có lỗi này. Clock metric của A/B (skew, power, số buffer) không phụ thuộc driving cell ở input, nên quyết định chọn A vẫn giữ.
- **Bằng chứng.** `MVT_LIB .../slow_vdd1v0_basicCells_lvt.lib (library (slow_vdd1v0_lvt) {)` cùng 3 dòng tương tự. Không có dòng `**WARN: (IMPCTE-285)` nào trong `01_init`, `04_place`, `05_cts`, `05h_hold`, `06_route` của `p3p4_u60_mvt`. Trước CTS: in2reg +0.621 ns ở run sửa và +0.714 ns ở run lỗi, nên ảnh hưởng của lỗi lên số timing là nhỏ. Dù vậy, constraint vẫn phải được áp đúng.

## L-37. Route: antenna PAR ở Metal7 trên net clock, diode và route lại không sửa được (đã sửa bằng ECO buffer)

- **Hiện tượng.** `run p3p4_u60_mvt`, `logs/06_route.log`: cổng cuối báo `ROUTE_GATE drc=0 opens=0 antenna=6`, kèm `Total number of process antenna violations: 6 Viols  Number of nets violated: 2.`
  - Net `CTS_8` (pin `CTS_idc_buf_00093 (CLKBUFX2LVT) A`) và `u_core/CTS_20` (pin CK của 5 ICG `TLATNTSCAX2LVT`/`X3LVT`).
  - Ví dụ: `LAYER Metal7: Area(30.7136) ... G.Area(0.0324) ... VIO: PAR / Ratio (947.9506 / 475.0000)`.
  - Router báo `# 0 diode(s) added` dù đã đặt `route_design_antenna_diode_insertion true`.
- **Nguyên nhân.**
  - Đây là các net trunk dùng NDR `CTS_2W2S` (rộng gấp đôi) trên Metal7/Metal8, nối vào pin có gate area rất nhỏ. Mọi cỡ TLATNTSCA LVT (X2 đến X20) đều có `ANTENNAGATEAREA 0.0162` ở CK, nên chỉ cần khoảng 8 µm dây M7 2W là đã vượt `ANTENNAAREARATIO 475`.
  - LEF Metal7 chỉ có PAR (`ANTENNAAREARATIO`) và cumulative (`ANTENNACUMDIFFAREARATIO`). Diode `ANTENNA` (`ANTENNADIFFAREA 0.3439`) chỉ giúp được rule cumulative, nên không chèn diode nào. Tăng kích thước ICG cũng không giúp vì gate area không đổi.
  - Thử xoá route rồi `route_eco` 3 vòng (`ant_probe.tcl`): 6 → 2 → 2 → 2 vi phạm, còn lại 2 pin trên `u_core/CTS_20`.
- **Cách sửa.** Thêm `physical_design/v2/scripts/ant_fix.tcl`, được `06_route.tcl` gọi sau `route_eco -fix_drc`:
  1. `check_antenna`, rồi `delete_routes -net <các net trong report>` và `route_eco` để router nhảy layer.
  2. Với mỗi pin còn vi phạm: `eco_add_repeater -pins <pin> -cells CLKBUFX4LVT -location <toạ độ pin> -name ANT_ECO_BUF_<k>`, rồi `route_eco`. Buffer cắt đoạn dây M7 dài ra khỏi gate CK.
  3. `opt_design -post_route -drv`, `opt_design -post_route -hold`, rồi `route_eco -fix_drc`.
  - Hai lỗi gặp khi viết script này:
    - `-relative_distance_to_sink` báo `IMPOPT-3135 ... supported only for one-sink nets`, nên đổi sang `-location`.
    - `-pins [list $p]` báo `IMPOPT-168: Cannot find term '{u_core/g_pp[3]...CK}'` vì `list` bọc tên có `[..]` trong ngoặc nhọn, nên đổi thành `-pins $p`.
  - Probe trên DB cho thấy vòng ECO làm hold giảm từ +0.028 xuống +0.004 ns, nên thêm bước `-hold`.
- **Bằng chứng.** `logs/06_route.log1`: `ANT_ECO_0 = 6`, `ANT_ECO_1 = 2`, 2 dòng `ANT_ECO_BUFFER`, `ANT_ECO_2 = 0`, `ROUTE_GATE drc=0 opens=0 antenna=0`, `STAGE_06_ROUTE_DONE`. `reports/route/06c`: `No DRC violations were found`, connectivity `Found no problems or warnings.`, max_tran 0, setup +0.046 ns, hold +0.029 ns.

## L-38. PVS DRC: stack via không đủ 2 cut thẳng hàng (`VIAk.X.3_VIAk.X.4`), Innovus không bắt được (đã sửa)

- **Hiện tượng.** PVS DRC (`pvlDRC.rul` gpdk045, bật `CHECK_DENSITY`) trên `sa_top_final.gds` của `p3p4_u60_mvt` (clock M5–M8, via đơn cut) báo `VIAk.X.3_VIAk.X.4` 373, `_2` 57, `_3` 17, tổng **447**, kèm caption `Metal1 through Metal6 stack must have two or more stacked Vias at all levels`. Innovus `check_drc` vẫn báo 0, vì rule này không có trong LEF. Report lưu ở `pvs/drc_prefill_l38`.
- **Nguyên nhân.**
  - Deck định nghĩa: `select -enclose metal_1_6_stack via_1_5_stack -eq 1`. Vùng mà M1..M6 chồng lên nhau chỉ chứa đúng 1 khối giao của Via1..Via5 thì bị tính lỗi. Tương tự cho M2..M7 và M3..M8.
  - Route type clock đặt ở 05 (trunk M7/M8 với NDR `CTS_2W2S`, leaf M5/M6) buộc dây clock đi từ pin M1 lên M5–M8 bằng stack thẳng. `via_probe.tcl` tìm thấy net clock (`CTS_*`, `rc_gclk_*`) tại 429 lần xuất hiện ở các điểm lỗi.
  - Thử lần 1: NDR `-min_cut {Via1:Via7 2}`, `-prefer_multi_cut_via`, `route_detail_use_multi_cut_via_effort high`. Kết quả còn **287** (226 / 44 / 17, `pvs/drc_prefill_l38b`). `via_probe2.tcl` cho thấy via đã là 2 cut, nhưng router xen kẽ hướng theo lớp (`M2_M1_1x2_VV_C`, `M3_M2_2x1_VH_E`, `M4_M3_2x1_HV_W`, ...). Cặp dọc giao cặp ngang chỉ còn 1 cột cut chung, nên `-eq 1` vẫn đúng.
- **Cách sửa.**
  1. `05_cts.tcl`: hạ clock xuống trunk M4/M5 (`CTS_2W2S`, `-min_cut {Via1:Via4 2}`) và leaf M3/M4 (`CTS_LEAF_2CUT`, `-min_cut {Via1:Via3 2}`), multi-cut effort `high` (người dùng chọn ngày 2026-12-24). Stack clock cao nhất còn M1→M5. Kết quả: **36** lỗi (27 / 9 / 0, `pvs/drc_prefill_l38c`), toàn bộ trên net signal (`via_probe.tcl`: `CLASS signal 111`, không có net clock).
  2. Thêm `run_pvs_drc.sh`: sau DRC, ghi toạ độ lỗi via stack ra `viastack_pts.txt` (µm).
  3. Thêm stage `06v_viafix.tcl`, chạy sau 06, quy trình như sau:
     - Đọc `viastack_pts.txt`. Tại mỗi điểm, chọn net có via phủ từ 5 tầng cut trở lên.
     - Với các net đó: `set_route_attributes -nets <n> -top_preferred_routing_layer 5 -preferred_routing_layer_effort hard`, rồi `delete_routes -net` và `route_eco`.
     - Chạy `opt_design -post_route -drv`, lặp `route_eco -fix_drc`, rồi cổng kiểm.
     - Sau đó chạy 07 và PVS DRC, lặp đến khi danh sách điểm rỗng.
     - Vòng 1 chọn được 31 net và đưa via stack về 0, nhưng 07 báo max_tran 7 net (93 term, −0.075 ns) do dây bị kéo dài trên lớp thấp. Vì vậy `-drv` được thêm vào 06v, và vòng 2 đưa max_tran về 0.
- **Bằng chứng.** `logs/06v_viafix.log`: `VIAFIX_POINTS = 36`, `VIAFIX_NETS = 31`. `logs/06v_viafix.log1` (vòng 2): `VIAFIX_POINTS = 0`, `VIAFIX_GATE drc=0 conn_problems=0 antenna=0`. PVS `pvs/drc_prefill/result.sum`: không còn `VIAk.X.3*`, `VIASTACK_POINTS 0`, `Total DRC Results : 14` (chỉ còn density).
- **Đánh đổi** (bản clock M5–M8 có `min_cut` so với bản M3–M5 cuối):
  - Skew clk 0.134 → 0.169 ns.
  - Insertion 0.416–0.551 → 0.366–0.534 ns.
  - Clock power 0.771 → 0.828 mW.
  - Setup +0.028 → +0.015 ns.
  - Hold +0.029 → +0.007 ns: bước `-drv` của 06v kéo hold xuống dưới target 0.03 nhưng vẫn dương.

## L-39. Route: một vòng `route_eco -fix_drc` để sót 1 lỗi spacing Metal1 (đã sửa)

- **Hiện tượng.** Lần chạy 06 đầu tiên với NDR `min_cut` (`logs/06_route.log3`): `ROUTE_GATE drc=1 opens=0 antenna=0`. Lỗi là `SPACING: ( ParallelRunLength Spacing ) Regular Wire of Net u_core/g_pp[1].u_pp/n_2846 & Regular Wire of Net u_core/g_pp[1].u_pp/n_2842 ( Metal1 )` tại (101.340, 75.060). Report lưu ở `reports/route_l39`.
- **Nguyên nhân.** Chỉ có một lần `route_eco -fix_drc` sau `ant_fix.tcl` (opt DRV/hold), và lần đó không sửa hết.
- **Cách sửa.** Trong `06_route.tcl` (và `06v_viafix.tcl`): lặp `check_drc` → `route_eco -fix_drc` tối đa 3 vòng, dừng khi DRC = 0.
- **Bằng chứng.** `logs/06_route.log4`: `DRC_ECO_PASS 1 before = 1`, `DRC_ECO_PASS 2 before = 0`, `ROUTE_GATE drc=0 opens=0 antenna=0`.

## L-40. Metal fill bằng PVS: deck không sinh fill, không merge được với GDS, và fill vi phạm spacing (đã sửa)

- **Hiện tượng.** Gặp lần lượt 4 lỗi khi chạy `pvlFILL.rul` của gpdk045 (bản copy trong `pvs/fill/`) rồi DRC trên GDS + fill:
  1. Đổi `layer_map 99` thành 235 (DIEAREA trong map của Innovus): `pvs_fill.log` chạy xong, nhưng `result.sum` báo `LAYER prBoundary ... Total Original Geometry: 0` và mọi rule `MetalN_FILL ... Total Result 0`, tức không sinh fill nào.
  2. Dùng phương án có sẵn trong deck, `create_polygon 0 0 602.6 602.11 bulk;`: `[ERROR] Undefined layer 'bulk'`. Các thứ tự tham số khác thì báo `CREATE_POLYGON: Invalid arguments`.
  3. DRC với 2 dòng `layout_path` (GDS + `fill.gds`): `[INPUT ERROR] Multiple definition of cell sa_top.`
  4. Sau khi merge được: `METAL3.SP.1.1` 4 lỗi (`Metal3 to Metal3 spacing must be >= 0.07 um`). Trước fill rule này bằng 0. Hình lỗi là góc chạm góc, ví dụ (135.080, 431.005) với (135.115, 431.015), cách nhau khoảng 0.036 µm.
- **Nguyên nhân.**
  - (1) GDS do Innovus xuất không có hình nào ở lớp mà deck dùng làm vùng fill.
  - (2) Cú pháp `create_polygon` trong comment của deck không chạy được trên PVS 25.1.
  - (3) `fill.gds` (results_db của deck) cũng có top cell `sa_top`.
  - (4) Deck sinh lưới `rect_gen` riêng cho từng vùng trống, nên góc fill của hai vùng sát nhau có thể gần nhau hơn spacing tối thiểu. Khoảng cách fill tới dây thiết kế đã được giữ bằng `size ... -by d2f`.
- **Cách sửa** (`physical_design/v2/pvs/run_pvs_fill.sh`, `run_pvs_drc.sh`).
  1. Vùng fill dùng `extent bulk;` (hộp bao layout), và comment 2 dòng `and/not prBoundary`. Cách này được chọn sau khi thử 4 cú pháp trong `pvs/filltry/`.
  2. Proc `fill` của deck được sửa như sau:
     - `rect_gen ... ${layer}_FRAWR;` (lớp thô, không bọc trong `rule`; trong `rule` thì báo `Undefined layer 'Metal1_FRAWR'`).
     - `exte ${layer}_FRAWR ${layer}_FRAWR -lt <spacing min> -output region ${layer}_FV;`
     - `select -interact -not ${layer}_FRAWR ${layer}_FV ${layer}_FOK;`
     - `rule ${layer}_FILL { copy ${layer}_FOK; }`
     - Spacing min lấy theo rule DRC: 0.07 µm cho M1–M9, 0.20 µm cho M10/M11. Lần thử đầu dùng ngưỡng bằng `f2f` (0.12) đã xoá gần hết fill (M1 từ 943344 còn 41339).
  3. `run_pvs_drc.sh` có thêm `FILL_GDS=<fill.gds>`: deck có thêm dòng `layout_path` thứ hai và `layout_allow_duplicate_cell YES;`, và không truyền `-gds` trên command line (vì nó ghi đè `layout_path`).
- **Bằng chứng.**
  - `pvs/fill/result.sum`: M1 943344, M2 1604921, M3 1563933 (giảm 8 hình so với lần không lọc), M4–M9 2.09–2.85 triệu, M10 381367, M11 381267 hình fill. `fill.gds` 151 MB, chạy 27 s.
  - `pvs/drc_postfill/result.sum`: `LAYER Metal1 ... Total Original Geometry: 960769` (trước fill là 24265, nên fill đã được merge), `VIASTACK_POINTS 0`, `Total DRC Results : 2`, chỉ còn `OXIDE.D.1` và `OXIDE.D.2`.
- **Giới hạn.**
  - Fill chỉ có trong GDS, không có trong DB Innovus, nên timing không tính coupling của fill (người dùng đã chọn PVS fill).
  - `OXIDE.D.1/D.2` là waiver: deck của PDK không fill oxide/active (người dùng đồng ý ngày 2026-12-24).

## L-41. PVS antenna báo lỗi mà Innovus `check_antenna` báo 0: deck coi chân CK là diode (đã phân tích, 16 net đã sửa)

- **Hiện tượng.**
  - `run_pvs_ant.sh` trên GDS 07 sau L-44 báo 105 lỗi: ANT.4.M4 59, M5 21, M6 2, M7 1, ANT.5.V3 22.
  - Cùng DB đó Innovus `check_antenna` báo 0. Probe cũ (`ant_probe4.tcl`) cho PAR Metal4 của các net này chỉ khoảng 3–94, ngưỡng là 475.
  - Giả thuyết "thiếu via" bị loại, vì LVS đã MATCH.
- **Nguyên nhân.**
  - Ngưỡng hai bên giống nhau: LEF `ANTENNAAREARATIO` metal 475 / via 25, deck `ANT.4.Mn -gt 475`, `ANT.5.Vn -gt 25`.
  - Chênh lệch nằm ở diện tích gate. Deck dùng `-rdb ... -by_layer metal4_conn gate` để in giá trị từng net. Net `L262186_2` có M4 = 23.736 µm², đúng bằng con số Innovus. Nhưng gate PVS chỉ thấy 0.0324 µm² (2 chân CK), trong khi Innovus thấy 1.8918 µm².
  - Deck định nghĩa `metal1_with_diode = metal1_conn interact > 1 diff_diode` (hoặc chạm diffusion ≥ 0.1 µm²) và loại các hình này khỏi đường nối xuống gate (`metal1_wo_diode`). Như vậy "chạm" được tính theo hình học, không cần contact.
  - Chạy PVS riêng trên cell `SDFFQX1HVT`: hình M1 [0.260 0.780 0.505 1.115] bị xếp vào `metal1_with_diode`. Đây đúng là polygon `PIN CK` trong LEF, một chân input nằm đè lên diffusion. Vì vậy gate CK của gần hết flop bị bỏ khỏi mẫu số, và các mảnh M4/V3 của net clock bị báo vượt ngưỡng.
  - Ghi chú: deck không trừ tác dụng bảo vệ của diffusion phía driver (M1 của driver cũng bị loại theo cách trên). Vì thế 20 lỗi còn lại khi chạy chế độ `DIODE=cont` có thể không phải lỗi vật lý. Innovus coi chúng là đã được driver bảo vệ.
- **Cách sửa.**
  - `run_pvs_ant.sh` thêm chế độ `DIODE=cont` (thư mục `pvs/ant_cont`): `metal1_with_diode = select -interact metal1_conn cont_diode`, tức là chỉ M1 có contact xuống diffusion mới được coi là diode. Deck PDK vẫn chạy song song và không bị sửa.
  - Với `DIODE=cont`: 105 → 20 lỗi (ANT.4.M5 17, M6 2, M7 1). Probe `ant_probe7.tcl` map 20 điểm về 16 net tín hiệu. Mỗi net có 1–2 tải và một đoạn dây 96–182 µm trên M5/M6/M7. Giá trị rdb: ratio 478–702 với gate 0.0162 µm².
  - `06v_viafix.tcl`: mỗi net được chèn 1 `BUFX2` (`ANTBUF_n`) ở giữa đường bằng `eco_add_repeater -relative_distance_to_sink 0.5`. Net nhiều tải không dùng được cách này (`IMPOPT-3135 ... supported only for one-sink nets`), nên dùng `-location` tại trung điểm giữa driver và trọng tâm các tải. Sau đó `delete_routes` cả hai nửa net rồi `route_eco`.
  - Trong lúc sửa gặp 2 lỗi của chính script, cả hai đều bị cổng chặn:
    1. Đếm `get_db insts ANTBUF*` ra 0 vì tên có hierarchy (`u_csr/ANTBUF_4`). Sửa: lọc theo `-if {.base_name == ANTBUF_*}`.
    2. Số thứ tự `ANTBUF_n` tiếp tục từ các lần chạy 06v trước, và cổng chỉ đếm các buffer mới.
  - Route lại sinh 3 điểm `VIAk.X.3_VIAk.X.4` mới trên 2 net (`u_csr/ANTNET_15`, `u_csr/FE_OFN3433_n_379`), đã sửa bằng vòng 06v tiếp theo (L-38).
- **Bằng chứng.**
  - `pvs/ant_dbg/m4.rdb`, `pvs/ant_dbg/r_SDFFQX1HVT/c.db`, `logs/ant_probe7.log`.
  - `logs/06v_viafix.log6`: `ANTFIX_BUFFERS = 16`. `logs/06v_viafix.log7`: `VIAFIX_POINTS = 3`, `VIAFIX_GATE drc=0 conn_problems=0 antenna=0 invx6lvt=0`.
  - `logs/chain_l45.out`: `pvs/ant_cont` **0 lỗi**. Deck PDK còn 93 lỗi (ANT.4.M4 58, M5 16, ANT.5.V3 19), tất cả là dạng chân CK bị coi là diode nêu trên.
- **Waiver W-ANT-1** (người dùng duyệt ngày 2026-12-25).
  - *Phạm vi:* 93 lỗi của deck PDK `pvlAnt.rul` trên GDS `chain_l45`: ANT.4.M4 58, ANT.4.M5 16, ANT.5.V3 19. Danh sách điểm nằm trong `pvs/ant/ant_pts.txt`.
  - *Lý do:* deck coi hình M1 chỉ nằm đè lên diffusion (không có contact) là diode. Hình M1 đó (ví dụ `PIN CK` của `SDFFQX1HVT`) bị loại, nên gate của nó mất khỏi mẫu số. Trên cùng net, M4 là 23.736 µm² ở cả hai tool, nhưng gate PVS chỉ đếm được 0.0324 µm², còn Innovus đếm 1.8918 µm².
  - *Điều kiện:* cùng GDS phải có 0 lỗi ở cả Innovus `check_antenna` và PVS `DIODE=cont` (deck PDK chỉ đổi định nghĩa `metal1_with_diode` sang `cont_diode`, ngưỡng giữ nguyên).
  - *Giới hạn:* `DIODE=cont` là định nghĩa do dự án tự sửa, không phải deck foundry. Ở tapeout thật, foundry phải xác nhận định nghĩa này. Mọi lần chạy sau phải báo cả hai con số: deck PDK và `DIODE=cont`.

## L-42. PVS LVS: netlist v2 có phân cấp, công thức v1 chỉ giữ module `sa_top` (đã sửa)

- **Hiện tượng.** Lần LVS đầu trên `p3p4_u60_mvt` (`pvs/lvs/pvs_lvs.log`, 231 s): `ERROR (NVN-14000): Instance master 'sa_core_N8_DW8_ACC_W19_OUT_W32_CFG_W434' in cell 'sa_top' could not be found.` Kết quả `Run Result : LVS ABORT`, `[ERROR] Comparison Aborted`. Phần extraction vẫn sạch.
- **Nguyên nhân.**
  - Công thức v1 (L-09) bỏ stub std-cell bằng cách chỉ giữ `module sa_top`. Cách này đúng với netlist v1 vì v1 phẳng.
  - Netlist PG của v2 (`saveNetlist -phys -includePowerGround`) có phân cấp: 439 module, trong đó 181 là stub std-cell và 258 là module thiết kế (`sa_core_*`, `sa_pe_*`, `RC_CG_MOD_*`, ...).
  - Sau khi sửa, lần chạy thứ hai báo `MISMATCH` với 2 instance `** missing inst **`: `u_core/RC_CG_HIER_INST6` (`RC_CG_MOD_6`) và `u_core/g_pp[0].u_pp/RC_CG_HIER_INST99` (`RC_CG_MOD_436_5057`). Hai module này rỗng (`module RC_CG_MOD_6 ();` rồi `endmodule`), là clock-gating Genus đã tối ưu hết, nên layout không có gì tương ứng.
- **Cách sửa** (`physical_design/v2/pvs/run_pvs_lvs.sh`).
  - Lấy danh sách `.SUBCKT` của 3 file CDL (1557 cell) và giữ mọi module **không** nằm trong danh sách đó.
  - Module rỗng (`();` rồi `endmodule` ngay sau) được thêm vào `lvs_delete_cell`, giống filler.
- **Bằng chứng.** `logs/pvs_lvs.out`: `LVS_NETLIST modules=258 lines=712568 cdl_cells=1557`, `LVS_EMPTY_MODULES RC_CG_MOD_6 RC_CG_MOD_436_5057`. Kết quả cuối xem L-43.

## L-43. GDS multi-Vt: mọi cell LVT/HVT bị ghi thành vỏ trỏ tới cell SVT, mất lớp Vt (đã sửa)

- **Hiện tượng.**
  - LVS lần 2 (sau L-42, 1423 s): `Run Result : MISMATCH`, `[ERROR] Instance Subtype Mismatches`. Layout extract toàn bộ MOS thành `MP(G45P1SVT)` / `MN(G45N1SVT)` (359,333 mỗi loại), trong khi schematic có SVT 133,370, LVT 100,013 và HVT 118,820. Ví dụ `X5/X551/X0/M0 MN(G45N1SVT)` so với `u_core/RC_CG_DECLONE_HIER_INST/RC_CGIC_INST/Mmn1 MN(G45N1LVT)`.
  - Nối dây thì đã khớp: nets 178,389 : 178,389, pins 498 : 498, 0 device unmatched.
  - Log 07: `IMPOGDS-4003 Ignoring duplicate structure OR2X1LVT` (... `EMS-27` vượt giới hạn 20 dòng). S5 / 07 trước đây ghi nhận 22 lần cảnh báo này mà chưa giải thích được.
- **Nguyên nhân.**
  - Trong `gsclib045_lvt_macro.lef` và `gsclib045_hvt_macro.lef` của PDK, cả 487/487 macro đều ghi FOREIGN là tên cell SVT, ví dụ `MACRO INVX1LVT ... FOREIGN INVX1 0 0 ;`.
  - Vì vậy `write_stream` ghi `INVX1LVT` thành một structure chỉ có `SREF INVX1`. Structure `INVX1LVT` thật trong `gsclib045_lvt.gds` (có lớp 26/27 Nlvt/Plvt) và `*HVT` (lớp 18/23 Nhvt/Phvt) bị coi là trùng tên nên bị bỏ.
  - GDS cuối không có hình nào ở các lớp 18/23/26/27. Đo bằng parser GDS (perl): GDS PDK `INVX1LVT: ... 26/0:1 27/0:1`, còn GDS cuối `INVX1LVT: SREF:INVX1:1`.
  - Thuộc tính `foreign_cells` của `base_cell` là read-only: `set_db` báo `IMPDBTCL-252` (probe `scripts/probes/foreign_probe.tcl`).
- **Cách sửa.**
  - `make_mvt_libs.sh` tạo `physical_design/v2_libs/gsclib045_{lvt,hvt}_macro.lef`: bản sao chỉ đổi FOREIGN thành đúng tên MACRO. Script kiểm tra số dòng đổi = số macro = 487 và FOREIGN ≠ MACRO = 0. PDK không bị sửa.
  - `01_init.tcl` dùng các bản sao này cho các run sau.
  - Run hiện tại có stage mới `07s_stream.tcl`: `read_db sa_07_final.enc -lef_files {tech, SVT, v2_libs LVT, v2_libs HVT}`, chặn nếu còn FOREIGN sai, rồi chạy lại `write_stream` y như 07. Placement, route và filler không đổi vì hình học cell 3 Vt giống nhau, chỉ khác lớp Vt. GDS cũ được giữ lại là `results/sa_top_final_l43.gds`.
- **Bằng chứng.**
  - `logs/07s_stream.log`: `FOREIGN_MISMATCH = 0 of 974`, 0 `IMPOGDS-4003`, 54 s.
  - GDS mới: `18/0:21 23/0:21 26/0:109 27/0:109`, `INVX1LVT: 1/0:4 ... 26/0:1 27/0:1`.
  - `pvs/lvs/sa_top.lvsrpt.cls` (343 s): **`Run Result : MATCH`**, `ERC Results: Empty`, `Extraction Clean`. Sau reduction: SVT 57,825/52,666, LVT 39,318/42,992, HVT 60,016/57,280 (P/N), layout = schematic, 510,190 device, 178,389 net, 498 pin.
- **Còn phải làm.** PVS DRC (deck có rule NLVT/PLVT/NHVT/PHVT), fill và antenna trước đây chạy trên GDS cũ (không có lớp Vt), nên phải chạy lại trên GDS mới. Kết quả xem L-44.

## L-44. PVS DRC trên GDS có lớp Vt: khe FILL1 giữa 2 cell cùng Vt và GDS của INVX6LVT (đã sửa)

- **Hiện tượng.** PVS DRC trước fill trên GDS của 07s (L-43) báo 2846 lỗi. Trước L-43 chỉ có 14 lỗi, vì GDS cũ không có lớp Vt.
  - `NLVT.SP.1` và `PLVT.SP.1` mỗi rule 1000 lỗi (PVS dừng đếm ở 1000), `NHVT.SP.1` và `PHVT.SP.1` mỗi rule 409.
  - `NLVT.X.2` và `PLVT.X.2` mỗi rule 4 lỗi.
  - Via stack: `VIAk.X.3_VIAk.X.4` 2 lỗi, `_2` 4 lỗi.
  - Còn lại là density (METAL1..11, OXIDE).
  - Sau fill vẫn còn 2834 lỗi.
- **Nguyên nhân.**
  - *SP.1.* Cell LVT/HVT vẽ Nlvt/Plvt (Nhvt/Phvt) lấn ra ngoài biên cell 0.06 µm. Khi filler `FILL1` (SVT, 1 site = 0.2 µm) nằm giữa 2 cell cùng Vt, khoảng cách implant chỉ còn 0.2 − 2 × 0.06 = 0.08 µm, trong khi rule đòi ≥ 0.12 µm.
    - Probe `scripts/probes/vt_probe.tcl` map các điểm lỗi về cell. Lúc đó có 5687 khe như vậy (LVT 5278, HVT 409). Số HVT khớp đúng với 409 lỗi của PVS.
    - LEF của cell không có hình implant, nên Innovus (`check_drc`, `addFiller -doDRC`) không thấy lỗi này.
  - *X.2.* Bản thân GDS của `INVX6LVT` trong PDK có một hình Nlvt ở y 3260–3560 (nằm trong Nwell) và một hình Plvt ở y −140–160 (nằm ngoài Nwell), tính theo đơn vị 2000/µm. `INVX6` và `INVX6HVT` thì sạch. Design có 4 instance `INVX6LVT`, khớp với 4 lỗi mỗi rule.
  - *Via stack.* Opt sau CTS và route của vòng này sinh thêm 6 điểm stack mới trên 5 net. Cùng loại lỗi với L-38.
- **Cách sửa.**
  - `common.tcl`: `INVX6LVT` vào `dont_use`. Proc `vt_fill1_gaps` tìm các `FILL1` có ô trái và ô phải cùng Vt khác SVT.
  - `06v_viafix.tcl`: `eco_update_cell` đổi 4 instance `INVX6LVT` sang `INVX6` (cùng footprint và pin), rồi `opt_design -post_route -setup -hold`. Cùng stage đó sửa 6 điểm via stack theo L-38. Cổng thêm điều kiện `invx6lvt=0`.
  - `07_finish.tcl`: sau `addFiller`, các `FILL1` ở khe LVT/HVT được đổi sang `FILL1LVT` / `FILL1HVT`. Hai cell này cùng kích thước và không có pin, implant của 2 cell hai bên nối liền qua chúng. Cổng `FINISH_GATE` thêm `vt_fill1_gaps=0`, `invx6lvt=0`, `foreign=0`.
  - Khi chạy, cách đổi filler này hỏng 2 lần. Cổng đều chặn được nên không có GDS hỏng nào được ghi ra:
    1. `IMPOPT-3585 Instance 'FILLER_T_1_11' is marked as fixed. eco_update_cell command will skip this instance.` Nguyên nhân là `addFiller -markFixed`, nên `eco_update_cell` bỏ qua cả 5245 filler: `vt_fill1_gaps=5663` (`logs/07_finish.log6`). Sửa: đặt `place_status placed` trước khi đổi, đổi xong đặt lại `fixed`.
    2. `IMPOPT-3750 Cannot change cell 'FILL1' to cell 'FILL1LVT' because the two cells are not functionally equivalent` (`logs/07_finish.log7`). Thử tắt kiểm tra tương đương thì mỗi instance lại báo `IMPSP-2002 Density too high (100.0%)` vì ECO cố legalize. Sửa: `set_db eco_check_logical_equivalence false` và `set_db eco_refine_place false` trong lúc đổi. Probe `scripts/probes/fill_probe.tcl` thử 5 LVT + 5 HVT: đổi đúng cell, vẫn `fixed`, `moved=0`, 0 `**ERROR`.
  - `run_pvs_lvs.sh`: thêm `FILL1LVT FILL1HVT` vào `lvs_delete_cell`. Lần LVS đầu sau khi đổi filler báo `MISMATCH`, `** missing inst **` ở `FILLER_T_0_*`, vì filler rỗng mới chưa được xóa như filler SVT (L-11).
- **Bằng chứng.**
  - `logs/06v_viafix.log3`: `INVX6LVT_SWAP = 4`, `VIAFIX_POINTS = 6`, `VIAFIX_GATE drc=0 conn_problems=0 antenna=0 invx6lvt=0`.
  - `logs/07_finish.log8` (358 s): `VT_FILL1_SWAP LVT = 5245`, `VT_FILL1_SWAP HVT = 418`, `VT_FILL1_GAPS_LEFT = 0`, `FINISH_GATE drc=0 conn_problems=0 pg_problems=0 antenna=0 oai32x1=0 invx6lvt=0 foreign=0 vt_fill1_gaps=0`. 57977 std cell, 161576.874 µm², Vt SVT/LVT/HVT 23293/26930/7754, 76139 filler.
  - Timing (`reports/finish/timing`): setup WNS +0.018 ns, hold WNS +0.015 ns, TNS 0, max_tran/max_cap/max_fanout 0. Power vectorless 11.926 mW.
  - PVS DRC trước fill: 14 lỗi, chỉ density (METAL1..11.D.1, OXIDE.D.1/D.2), 0 lỗi Vt, `VIASTACK_POINTS 0`. Sau fill (`pvs/drc_postfill`): **2 lỗi, chỉ `OXIDE.D.1` / `OXIDE.D.2`**.
  - PVS LVS (318 s): **`Run Result : MATCH`**, `ERC Results: Empty`, 505,826 device, 176,207 net, 498 pin.
- **Còn mở.** PVS antenna vẫn còn 105 lỗi (ANT.4.M4 59, M5 21, M6 2, M7 1, ANT.5.V3 22), xem L-41. `OXIDE.D.*` là density lớp oxide, fill metal không sửa được: xem L-45.

## L-45. Mật độ Oxide 19.3 % (OXIDE.D.1/D.2): fill bằng DECAP2, và 3 lỗi phát sinh khi chèn DECAP sau route (đã sửa)

- **Hiện tượng.**
  - Sau L-44, PVS DRC sau fill còn đúng 2 lỗi: `OXIDE.D.1` (toàn chip phải > 30 % và < 80 %) và `OXIDE.D.2` (cửa sổ 300 × 300 µm, bước 150 µm, phải > 25 % và < 75 %).
  - Rule đo riêng (`density Oxide ... -rdb`, `pvs/ox_dbg`): toàn chip **19.35 %** (67417 / 348495 µm²), các cửa sổ 19.3–24.7 %. Poly 6.6 %.
- **Nguyên nhân.**
  - FILL1..FILL64 chỉ có Oxide ở 2 dải rail.
  - Deck fill của PDK (`pvlFILL.rul`) chỉ sinh metal, không sinh Oxide.
- **Cách sửa (`07_finish.tcl`).**
  - Thư viện có DECAP2..DECAP10. DECAP2 rộng 0.4 µm, có 0.41 µm² Oxide (khoảng 60 % diện tích cell), không có Vt implant, và có trong CDL.
  - `addFiller` chạy 2 lượt: `-cell DECAP2 -prefix DECAP`, sau đó FILL64..FILL1. Tiếp theo là `connect_global_net` VDD/VSS.
  - Trên đường đi gặp 3 lỗi, mỗi lỗi một lần chạy:
    1. **DECAP3..10:** lần đầu cho DECAP10..2 cùng lúc, `FINISH_GATE drc=5568`, toàn là `EndOfLine Spacing` Metal1. Probe `decap_probe.tcl` cho thấy DECAP3..10 vi phạm ngay bên trong cell (ví dụ DECAP3 có 1852 lỗi trong cell và 579 lỗi với dây), còn DECAP2 có 0 lỗi trên 10994 instance. Sửa: chỉ dùng DECAP2.
    2. **DECAP2 sau route:** `drc=54447`, gồm 42047 `Metal Short` và 11526 `ParallelRunLength Spacing` giữa dây M1 của tín hiệu và chân VDD/VSS bên trong DECAP2. `-doDRC` không chặn được. Xóa dần theo report DRC thì hội tụ chậm (8 vòng vẫn còn 743, `decap_probe2.tcl`). Sửa: xóa theo hình học mọi DECAP2 có dây M1 nằm trong bbox ± 0.1 µm, làm một lần (`DECAP_M1_CONFLICT = 20388` trên 245830). `check_drc` = 0 (`decap_probe3.tcl`).
    3. **`OXIDE.SP.3`** (N+ active cách P+ active ≥ 0.1 µm): ≥ 1000 lỗi. Probe `oxsp_probe.tcl` cho thấy cả 1000 điểm đều là DECAP2 nằm sát một std cell (NAND2X1* 539, INVX* 344, AOI21X1* 96, ...), không có cặp DECAP2–DECAP2 nào. Sửa: xóa DECAP2 nếu ô bên trái hoặc bên phải là cell khác DECAP2 (`DECAP_STDCELL_ABUT = 25908`). Lượt FILL lấp vào chỗ trống.
- **Bằng chứng** (`logs/chain_l45.out`, `logs/07_finish.log12`, 529 s).
  - `DECAPS = 199534`, `FILLERS = 71528`.
  - `FINISH_GATE drc=0 conn_problems=0 pg_problems=0 antenna=0 oai32x1=0 invx6lvt=0 foreign=0 vt_fill1_gaps=0`.
  - Setup WNS +0.014 ns, hold WNS +0.007 ns, TNS 0. Công suất vectorless 11.933 mW (leakage 0.0106 mW, trước khi có DECAP là 0.0083 mW).
  - PVS DRC trước fill 10 lỗi (METAL2..11.D.1, đều là density sẽ được fill), `VIASTACK_POINTS 0`. **PVS DRC sau fill: 0 lỗi.**
  - PVS LVS (508 s): **`MATCH`**, ERC rỗng, 505,892 device, 176,239 net (DECAP được so như device thật).

## L-46. Quantus signoff: layermap tự viết sai cú pháp (`IMPEXT-5064`) (đã sửa)

- **Hiện tượng.** `08q_quantus.tcl` chạy `extract_rc_effort_level signoff` với file map tôi tự viết, mỗi dòng có dạng `Metal1 metal1_conn`. Kết quả: `**ERROR: (IMPEXT-5064): Extraction could not be completed. This is because the syntax in the layermap file '.../qrc_layer.map' is incorrect since it does not use CCL syntax to define the layer` (`logs/08q_quantus.log`).
- **Nguyên nhân.** Quantus standalone đọc layermap theo cú pháp CCL (`extraction_setup -technology_layer_map ...`). Các mức effort `medium`/`high` (TQuantus/IQuantus) map lớp tự động nên không cần file này.
- **Cách sửa.** Dùng đúng file Innovus đã tự sinh khi chạy IQuantus (`extLogDir/IQuantus_24-Dec-2026_16:24:55_2703_6E5GxY/extr.sa_top.layermap.log`), lưu thành `physical_design/v2/qrc_layer.map`. Tên via là `via1..via9` và `via10_nocap`, không phải `Via1` như tôi đoán ban đầu.
- **Bằng chứng.** `logs/08q_quantus.log1`: `STAGE_08q_QUANTUS_DONE`, 397 s. Ghi ra 4 file SPEF (`results/spef/sa_top_RC_*.spef`, mỗi file 43.6–45.9 MB).

## L-47. Tempus đọc `mmmc.tcl` + SDC gốc: clock ideal, rồi thiếu latency I/O của CCOpt (đã sửa)

- **Hiện tượng.**
  - Lần 1 (`reports/signoff/08t_ideal`): report ghi `Net Latency: 0.000 (I)`, tức clock còn ideal. Setup −0.031 ns ở 4 endpoint.
  - Lần 2, sau khi thêm `set_propagated_clock [all_clocks]`: lệnh bị từ chối với `TCLCMD-1048: constraints are specified but no constraint mode is enabled interactively`.
  - Lần 3 (`reports/signoff/08t_sdc`): hold in2reg **−0.122 ns, 116 endpoint** (`u_core/w_q_reg`, `u_core/a_q_reg`), chỉ ở `FUNC_HOLD_SS_RCB_VIEW`. Innovus thì báo nhóm này dương. Path có launch tại input `w_data[33]` với `Net Latency 0.000 (I)`, còn capture là `0.394 (P)`.
- **Nguyên nhân.**
  - SDC là SDC trước CTS. Innovus tự propagate clock sau CTS, Tempus thì không.
  - CCOpt ghi thêm cho mỗi view một file `results/sa_07_final.enc/mmmc/views/<view>/latency.sdc`, chứa `set_clock_latency -source` âm trên `clk` và `PCLK` (ví dụ −0.527 ns cho `clk` ở `FUNC_SETUP_VIEW`). Đây là bước I/O latency update: các path IO được tính so với cạnh clock tại flop. File này nằm trong DB, không nằm trong SDC gốc.
- **Cách sửa (`08t_tempus.tcl`).**
  - `read_mmmc <sa_07_final.enc>/viewDefinition.tcl` (file tự chứa: lib, RC corner, mode SDC và `-latency_file` của từng view).
  - Sau đó chạy `set_interactive_constraint_modes [all_constraint_modes -active]`, `set_propagated_clock [all_clocks]`, rồi `set_interactive_constraint_modes {}`.
- **Bằng chứng.** `logs/08t_tempus.log4` (362 s): `Src Latency -0.527 / Net Latency 0.434 (P)`, hold ở cả 6 view ≥ +0.006 ns. Kết quả signoff đầy đủ ở bảng S6.

## S6: signoff RC (Quantus) + STA (Tempus) trên bản cuối `chain_l45`

| Engine | Setup WNS / TNS / FEP | Hold WNS | DRV |
|---|---|---|---|
| Innovus, TQuantus `medium` (07) | +0.014 ns / 0 / 0 | +0.007 ns | 0 |
| Innovus, Quantus `signoff` (08q) | **−0.063 ns / −0.506 ns / 26 path** reg2reg | +0.008 ns | max_tran 6 net (164 term), −0.013 ns |
| Tempus 23.10 SI, Quantus SPEF (08t) | **−0.058 ns / −0.660 ns / 32 endpoint** reg2reg, `FUNC_SETUP_VIEW` | +0.006 ns (`SCAN_HOLD_VIEW`) | max_tran 223 pin, −0.002 ns |

- Tempus: SPEF gắn đủ cho 64089/64089 net thật (100 %). Phần không gắn gồm 2239 net assign, 2184 net floating 0-term và 24 net 1-term. Glitch: 0 net lỗi ở cả 8 view. Recovery +1.676 ns, removal +0.033 ns. `SCAN_SETUP_VIEW` +43.88 ns.
- Path xấu nhất: `u_core/cfg_reg[299]/CK` đến `u_core/g_pp[2].u_pp/pl_q_reg[41]/D`, data path 2.848 ns. Path đi qua `cfg_reg` (fanout 97) → `BUFX2LVT` fanout 50 → `INVX3LVT` fanout 51 → cây cộng `g_pp`.
- Kết luận: RC signoff chậm hơn TQuantus đủ để làm âm setup khoảng 60–70 ps. Đã sửa bằng opt trên RC signoff, xem L-48 và S6c.
- PBA (`report_timing -retime path_slew_propagation`) chưa dùng được: chạy theo view với `-max_slack 0.05` thì báo `No constrained timing paths with given description found`. Chưa rõ nguyên nhân, nên số signoff đang lấy theo GBA.

## L-48. Setup âm trên RC signoff: post-route opt với Quantus signoff, lượt 1 thiếu margin (đã sửa)

- **Hiện tượng.**
  - S6: Tempus SI setup −0.058 ns (32 endpoint reg2reg). 06/06v tối ưu trên TQuantus (`extract_rc_effort_level medium`), nhanh hơn RC signoff khoảng 60–70 ps.
  - Lượt 1 của stage mới `06s_signoff_opt.tcl` (target setup 0, hold 0.03): Innovus RC signoff −0.063 → +0.006 ns, sau 07 còn −0.006 ns (1 path). Tempus SI (08t) **−0.018 ns, TNS −0.066 ns, 5 endpoint reg2reg**, hold +0.021 ns.
- **Nguyên nhân.**
  - Target setup 0: opt dừng ngay khi slack ≥ 0. Fill và DECAP ở 07 thêm coupling, Tempus SI bi quan hơn Innovus khoảng 12 ps, nên margin 0 không đủ.
- **Cách sửa (`06s_signoff_opt.tcl`).**
  - `read_db sa_06_route.enc`, cùng cài đặt extraction với 08q: `extract_rc_engine post_route`, `extract_rc_effort_level signoff`, `extract_rc_coupled true`, `extract_rc_lef_tech_file_map qrc_layer.map` (L-46). Cài đặt này lưu trong DB nên 07 cũng tính timing trên RC signoff.
  - `opt_design -post_route -setup -hold` với `opt_hold_target_slack 0.03`, **`opt_setup_target_slack 0.03`** (thêm ở lượt 2), rồi `route_eco -fix_drc`, các check và cổng `SIGNOFF_OPT_GATE`.
  - Chuỗi `chain_s6d`: 06v → 06s → 07 → PVS → 08q → 08t.
- **Bằng chứng (lượt 2, `logs/chain_s6d.out`).**
  - `logs/06s_signoff_opt.log1` (2573 s): setup +0.006 → **+0.032 ns**, hold +0.023 → +0.013 ns, TNS 0. `SIGNOFF_OPT_GATE drc=0 conn_problems=0 antenna=0 invx6lvt=0`.
  - `logs/07_finish.log14` (912 s): setup **+0.031 ns**, hold **+0.013 ns**, TNS 0, DRV 0. `FINISH_GATE drc=0 ... vt_fill1_gaps=0`.
  - `logs/08t_tempus.log6`: Tempus SI setup **+0.010 ns**, hold ≥ +0.009 ns ở cả 6 view, `all_violators.rpt` trống. Chi tiết ở S6c.
  - Đổi lại: hold chỉ còn +13 ps (Innovus), không đạt target 30 ps. Tool lấy bớt margin hold để bù cho setup.

## L-49. 06v: `IMPOPT-6218` tên `ANTBUF_n` trùng sau khi opt xóa buffer (đã sửa)

- **Hiện tượng.** Lần chạy đầu của `chain_s6d`, `logs/06v_viafix.log8`: `Instance 'u_csr/ANTBUF_8' already exists` (`IMPOPT-6218`). Cổng chặn: `06v_viafix: 5 antenna buffers for 7 nets`. DB không bị ghi vì lỗi xảy ra trước `write_db`.
- **Nguyên nhân.** Chỉ số buffer mới bắt đầu từ *số lượng* `ANTBUF_*` đang có. Sau 06s lượt 1, opt đã xóa một số buffer: còn 6 cái nhưng chỉ số không liên tục, trong đó có `ANTBUF_8` và `ANTBUF_10`. Đếm từ 6 nên tên số 8 bị trùng.
- **Cách sửa.** `06v_viafix.tcl` bắt đầu đánh số từ chỉ số lớn nhất: `regexp {ANTBUF_(\d+)$}` trên `.base_name` của các buffer cũ.
- **Bằng chứng.** `logs/06v_viafix.log9` (774 s): `ANTFIX_BUFFERS = 7 (earlier runs: 6)`, `VIAFIX_GATE drc=0 conn_problems=0 antenna=0 invx6lvt=0`.

## L-50. Voltus PGV: tên via trong layermap (`VOLTUS_LGEN-3228`) và 2 lỗi khi đọc DB Innovus (đã sửa)

- **Hiện tượng.**
  - `09p_pgv.tcl` lần 1 báo `VOLTUS_LGEN-3228` với layermap ghi `via1`.
  - Voltus `read_db` DB Innovus in 2 dòng `**ERROR`: `IMPSYT-6790` (`root.init` không nạp được) và `IMPTCM-48` (lệnh chỉ có trong Innovus, `setFPlanMode -extraRowPattern`). Cổng `**ERROR` của `run_pnr_v2.sh` vì thế đánh fail stage 09p dù log có `STAGE_09p_PGV_DONE`.
- **Nguyên nhân.**
  - Layermap của Voltus có dạng `<type> <tên lớp qrc> lefdef <tên lớp LEF>`. qrcTechFile đặt tên via là `Via1`..`Via9` và `via10_nocap`, khác với layermap Quantus của Innovus (L-46, `via1`..`via9`).
  - Hai lỗi kia là phần thiết lập riêng của Innovus lưu trong DB, Voltus không có. Kết quả không đổi.
- **Cách sửa.**
  - `physical_design/v2/voltus/lefdef.layermap`: `metal metalN_conn lefdef MetalN`, `via ViaN lefdef ViaN` (N = 1..9), `via via10_nocap lefdef Via10`.
  - `run_pnr_v2.sh`: với stage `09*`, cổng `**ERROR` chỉ bỏ qua đúng 2 mẫu `IMPSYT-6790.*root\.init` và `IMPTCM-48.*extraRowPattern`. Đã thử 3 trường hợp: lỗi thật vẫn fail, 2 lỗi trên thì pass, stage khác 09 vẫn fail.
- **Bằng chứng.** `logs/09p_pgv.log` (lần 1): `VOLTUS_LGEN-3228`. `logs/09p_pgv.log1`: `STAGE_09p_PGV_DONE`, ghi ra `voltus/pgv/techonly` và `voltus/pgv/stdcells` (186 cell). Ví dụ ADDFX1 có cap 2.82 fF.
- **Giới hạn.** Thư viện stdcell chỉ có view **Early**: EM và IR dùng lại Early, vì CDL của PDK không có tọa độ device.

## L-51. Antenna (`DIODE=cont`) và 1 stacked via còn lại sau lượt 2 (ghi nhận: sạch ở Innovus, không sửa)

- **Hiện tượng (GDS `chain_s6d`).**
  - PVS antenna `DIODE=cont` (`pvs/ant_cont/ant_pts.txt`): **12 lỗi**, ANT.4.M4 3, ANT.4.M5 9. Lượt 1 cũng có 12 lỗi (ANT.4.M5). 3 điểm trùng đúng tọa độ với lượt 1, các điểm khác nằm gần đó (vùng `u_csr`).
  - PVS DRC trước và sau fill: **1 điểm** `VIAk.X.3_VIAk.X.4` / `_2` ở (413.260, 206.585). Lượt 1 có 0 điểm.
  - Innovus `check_antenna` và `check_drc` trên cùng DB đều báo 0.
- **Nguyên nhân (đã biết một phần).**
  - Sau L-45/L-41, `chain_l45` có 0 lỗi `DIODE=cont`. 06s route lại các net để sửa timing (`route_eco` sau `opt_design`), làm xuất hiện lại các đoạn dây dài trên một lớp: 12 điểm ở lượt 1. 06v lượt 2 chèn 7 `ANTBUF` cho 7 net đó, nhưng 06s chạy ngay sau lại route tiếp.
  - Innovus không thấy lỗi vì tính bảo vệ của diffusion phía driver, deck thì không (L-41). Chưa map 12 điểm mới về net, nên chưa biết đây là net cũ hay net mới.
  - Lỗi via stack cùng loại với L-38. Innovus không biết rule này.
- **Quyết định (người dùng, 2026-12-25).** Giữ layout `chain_s6d` (timing signoff sạch), ghi 12 điểm `DIODE=cont` và 1 điểm via stack là hạn chế còn lại, rồi chuyển sang GLS có SDF và Voltus. Nếu sửa sau thì chạy 06v → 07 → PVS → 08q → 08t, **không** chạy 06s, và kiểm tra lại Tempus vì setup chỉ còn +10 ps.
- **Chốt (người dùng, 2026-12-25).**
  - Ghi nhận là **sạch ở Innovus**: `check_antenna` 0, `check_drc` 0 (`FINISH_GATE drc=0 ... antenna=0`). 13 điểm còn lại chỉ có ở deck PVS và không được sửa.
  - Hai mục tiêu chưa đạt cũng được chấp nhận: hold +13 ps theo Innovus (mục tiêu 30 ps) và setup Tempus +10 ps.
- **Bằng chứng.** `pvs/ant_cont/result.sum`: `ANT.4.M4 Total Result 3`, `ANT.4.M5 Total Result 9`. `pvs/drc_postfill/result.sum`: `VIAk.X.3_VIAk.X.4 Total Result 1`, `VIAk.X.3_VIAk.X.4_2 Total Result 1`. Deck PDK `pvs/ant`: ANT.4.M4 61, ANT.4.M5 18, ANT.5.V3 19 (98 lỗi, W-ANT-1).

## S6c: signoff sau opt trên RC signoff (`chain_s6d`, GDS cuối)

| Engine | Setup WNS / TNS | Hold WNS | DRV |
|---|---|---|---|
| Innovus, Quantus `signoff` (07) | **+0.031 ns** / 0 | +0.013 ns | 0 |
| Tempus 23.10 SI, Quantus SPEF (08t) | **+0.010 ns** / 0, `FUNC_SETUP_VIEW` | +0.014 (FUNC) / +0.015 (FF_RCW) / +0.206 (SS_RCB), +0.009 (SCAN) / +0.010 (SCAN FF_RCW) / +0.188 (SCAN SS_RCB) ns | 0 |

- Tempus: `all_violators.rpt` không có vi phạm (setup, hold, clock_period, skew, pulse_width, max/min transition, cap, fanout). Glitch `DC tolerance violations = 0`. Recovery +1.675 ns, removal +0.033 ns, `SCAN_SETUP_VIEW` +43.879 ns.
- 07 (`logs/07_finish.log14`): 58308 std cell, 162136.728 µm², Vt SVT/LVT/HVT 23294/27256/7758, `DECAPS = 198925`, `FILLERS = 71484`. Công suất vectorless 12.068 mW.
- PVS: LVS **MATCH**. DRC sau fill 1 điểm via stack, antenna `DIODE=cont` 12 lỗi (L-51). Deck PDK antenna 98 lỗi (W-ANT-1).
- So với S6: setup Tempus −0.058 → **+0.010 ns**, TNS −0.660 → 0.

## L-52. GLS có SDF: `altos_latch` không resolve được trong model LVT/HVT (`xmelab *E,CUVMUR`) (đã sửa)

- **Hiện tượng.** Lần đầu chạy `run_gls.sh PD_TAG=p3p4_u60_mvt`, elaborate hỏng ở cả slow và fast, mất 5–14 s: `xmelab: *E,CUVMUR ... instance '...RC_CGIC_INST@TLATNTSCAX6LVT<module>' of design unit 'altos_latch' is unresolved in 'slow_vdd1v0_basicCells_lvt.TLATNTSCAX6LVT:v'`. Có 169 instance, tất cả là latch của ICG LVT (`work_gls/chain_gls_fail1.out`).
- **Nguyên nhân.**
  - 3 file model (`gsclib045`, `_lvt`, `_hvt`) cùng định nghĩa các UDP, mỗi cái nằm trong include guard chung, ví dụ `` `ifdef _udp_def_altos_latch_ `` / `` `else `` / `` `define _udp_def_altos_latch_ `` / `primitive altos_latch`.
  - File SVT được đọc trước nên guard đã được define, và file LVT bỏ qua định nghĩa primitive của mình.
  - Với `-v`, xrun coi mỗi file là một library riêng, nên cell LVT không nhìn thấy `altos_latch` của file SVT.
- **Cách sửa.** Ở chế độ SDF, `run_gls.sh` nạp 3 file như source thường, không dùng `-v`. Tất cả nằm trong một worklib, primitive được định nghĩa một lần và dùng chung. File PDK không bị sửa.
- **Bằng chứng.** `work_gls/chain_gls_run2.out`: `elaborate rc=0 (15 s)`.

## L-53. GLS có SDF: X từ flop đầu của bộ đồng bộ và các lệnh chờ 50 ps trong `t_test_mode` (đã sửa)

- **Hiện tượng (lần 2, `work_gls/chain_gls_run2.out`).** Slow và fast cùng có 12/14 test PASS.
  - `t_postproc_sweep`: `xmsim: *E,TRNULLID: NULL pointer dereference` ở `sa_tb_pkg.sv:99` (`g.bias[c]`), thời điểm 12163.5 ns, kết quả `NO RESULT`.
  - `t_test_mode`: `ERROR test_mode: reset not bypassed`, `PRESETn assert`, `PRESETn bypass`, `rst_core_n not released after 2 edges`.
- **Nguyên nhân.**
  - *postproc.* Ở corner fast, ngay trước đó có hold violation `$setuphold<hold>` tại `u_core.u_sync_cfg_req.\sync_ff1_reg[0]`. Đây là flop đầu của bộ đồng bộ 2FF PCLK → clk, nên vi phạm ở chỗ này là chuyện bình thường. Notifier của model đẩy ra X, X lan tới `cfg_apply`, rồi `cur_cfg()` = `p_cfg_apply ? pend : act` với điều kiện X trả về handle null.
  - *test_mode.* TB đổi chân reset rồi kiểm tra kết quả sau `#0.05` ns, một giả định của mô phỏng zero-delay. Có SDF thì đường reset → mux test → `rst_*_n` chậm hơn 50 ps. Xung `PRESETn` dài 0.05 ns ngắn hơn độ rộng tối thiểu của chân RN, sinh ra `$width ( negedge RN ... 0.133 : 133 PS )` ở `u_rst_apb` / `u_rst_core`.
- **Cách sửa** (người dùng duyệt sửa TB, 2026-12-25).
  - `tb/v2/gls_sync.tfile` (mới): `PATH ... -tcheck` cho flop đầu của 8 bộ đồng bộ, tổng 10 flop: `u_core.u_sync_{cfg_req,cmd_req,enable}`, `u_csr.u_sync_{busy,cfg_ack,cmd_ack,err[0..1]}`, `u_rst_{apb,core}.rst_ff1_reg`. Mọi flop khác vẫn giữ timing check.
  - `run_gls.sh` ở chế độ SDF: `-tfile gls_sync.tfile -define GLS_SDF`.
  - `tb_sa_top.sv`: `localparam real TRST` = 1.0 ns khi có `GLS_SDF`, ngược lại vẫn là 0.05 ns như cũ. Các lệnh `#0.05` trong `t_test_mode` đổi thành `#TRST`.
- **Bằng chứng.** `work_gls/chain_gls.out` (lần 3): **slow 14/14 PASS, fast 14/14 PASS**, VCD `t_power` PASS. Xem bảng S7.

## L-54. Voltus 09s/09d/09v: 5 lỗi khi chạy rail lần đầu (đã sửa)

1. **`IMPDBTCL-248: 'rc_corner' is not a recognized object or attribute for object type 'delay_corner'`** (`logs/09s_static.log`).
   - Nguyên nhân: `voltus_common.tcl` lấy RC corner của view qua `.delay_corner.rc_corner`, attribute này không tồn tại.
   - Sửa: `read_spef` cho mọi RC corner, giống `08t_tempus.tcl`. View `FUNC_SETUP_VIEW` = `DC_SS_RCW` dùng `RC_WORST_125`.
2. **`VOLTUS-1322: Detect missing files for rail analysis`** (`logs/09s_static.log1`, `logs/09d_dynamic.log`).
   - Nguyên nhân: file current không nằm ở `power_output_dir`. Static ghi `static_VDD.ptiavg` cạnh `report_power -out_file`, còn dynamic ghi vào `power_output_dir`.
   - Sửa: `rail_common` nhận danh sách thư mục và dùng thư mục đầu tiên có `<kind>_VDD.ptiavg` (`RAIL_POWER_DATA ... from ...`).
3. **EM bị bỏ qua mà stage vẫn DONE.**
   - Hiện tượng: log có `Error in performing EM analysis` / `Error while parsing File: .../GPDK045_rcworst.ict` / `Error: At line: 11 : syntax error, unexpected WORD` / `Near token: diffusion`. Report `J/Jmax` để trống. Dòng lỗi không có tiền tố `**ERROR` nên cổng của runner không bắt được.
   - Nguyên nhân: `-ict_em_models` không đọc được file ICT đầy đủ.
   - Sửa: proc `em_ict_file` sinh `voltus/GPDK045_rcworst_em.ict` gồm block `process` và 22 block `conductor`/`via` chỉ giữ `em_model`. PDK không bị sửa. `run_pnr_v2.sh` thêm cổng `^Error (in|while) ` cho các stage `09*`.
4. **`report_power -out_file` cho ra file rỗng** ở dynamic và vector.
   - Nguyên nhân: đường dẫn tuyệt đối bị nối vào sau `power_output_dir`: `The profiling report is being output to the file .../voltus/vector_profile//home/EDA/...`.
   - Sửa: 09d/09v dùng tên file tương đối, rồi `file copy` sang `reports/voltus/...`.
5. **`VOLTUS_RAIL-5073: The number of steps 1700 exceeds the limit of 1000`** (09v, `logs/09v_vector.log1`).
   - Nguyên nhân: cửa sổ 5 chu kỳ = 17 ns, với bước 10 ps.
   - Sửa: bước 20 ps cho cả power và rail của 09v (850 bước).
- **Ghi nhận khác.**
  - Có `VOLTUS_POWR-3424 Cell ... has no power pin defined in LEF/PGV` (lib không có `pg_pin`). Rail vẫn nhận đủ current: `Total Number of Current Taps: 58308` = số std cell, `Total Static Current Loaded` 13.406 mA × 0.9 V ≈ 12.07 mW, khớp với `report_power`. Grid integrity: `Missing Cell Power-Grid Views: 0`, `Physically Disconnected Instances: 0`, `Instances with Floating Power Pins: 0`, `Dropped Voltage Sources: 0`.
  - 09d chạy trước bản sửa số 4: `reports/voltus/dynamic/power.rpt` rỗng, report thật nằm dưới `voltus/dynamic_power/home/...`. Số công suất lấy từ `logs/09d_dynamic.log1`.

## S7: GLS có SDF + Voltus (bản `chain_s6d`)

**GLS có SDF** (`tb/v2/run_gls.sh`, netlist `sa_top_postroute.v`, SDF signoff 08q, clk 3.4 ns, `+RATIO=294`, `TB_DLY=0.5`, seed 1)

| Corner | Kết quả | Timing violation |
|---|---|---|
| slow | **14/14 PASS** | 543 mỗi test (601 ở `t_reset_mid`), đều trong 1–2 ns đầu mô phỏng, trước khi reset xong |
| fast | **14/14 PASS** | 0, trừ `t_reset_mid` 12 |

- Elaborate có 1002 cảnh báo. `SDFNCAP`: delay vẫn được gắn qua `assign`. `SDFNET`: check RECREM mà model cell không có.
- VCD `t_power` (slow): `work_gls/p3p4_u60_mvt_sdf_slow_t3.4/t_power_s1.vcd`, 4608.7 ns.

**Voltus 23.10** (view `FUNC_SETUP_VIEW`: slow 0.9 V, 125 °C, `RC_WORST_125`, SPEF signoff; nguồn áp giả định ở giữa mỗi cạnh core ring, 4 điểm cho mỗi net; ngưỡng IR 5 % VDD)

| Phân tích | Công suất | IR VDD | IR VSS | Khác |
|---|---|---|---|---|
| Static (activity 0.2) | 12.068 mW | **1.54 mV** (metal10/11) | **1.652 mV** | EM avg J/Jmax tối đa 0.341 (VDD) / 0.366 (VSS), 0 vi phạm; Reff 2.64–16.62 Ω (rail), 1.08–4.79 Ω (`report_resistance`) |
| Dynamic vectorless (2 chu kỳ, 10 ps) | 11.907 mW | **5.71 mV** (metal1) | **5.25 mV** (metal10; `VSS.main.rpt` 5.505 mV) | decap đặt sẵn 0.126 nF, coupling 0.322 nF |
| Vector profile (VCD 4608.7 ns, 100 % net annotate) | khoảng 0.53 mW khi idle, tối đa 13.61 mW (2949.568–2995.655 ns) | — | — | dp/dt lớn nhất +7.595 mW mỗi bước 46 ns tại 967.8–1013.9 ns |
| Vector-based (2949.568–2966.568 ns, 5 chu kỳ, 20 ps) | 12.977 mW | **5.76 mV** (metal10) | **5.46 mV** (metal10; `VSS.main.rpt` 6.041 mV) | 0 vi phạm |

- Mọi IR đều < 1 % VDD (9 mV), xa ngưỡng 45 mV. Lưới M10/M11 cộng follow-pin dư cho block 12–13 mW.
- Giới hạn:
  - PGV stdcell chỉ có view Early (L-50).
  - Nguồn áp là giả định, vì block không có pad.
  - EM của lưới nguồn chỉ tính avg.
  - 09d chạy lại sau khi sửa L-54 số 4: `reports/voltus/dynamic/power.rpt` có `Total Power: 11.90708649`, khớp với lần chạy đầu.

**Signal EM** (Innovus `check_ac_limits`, stage `08e_signal_em.tcl`, ICT chỉ chứa EM như L-54, 125 °C, activity mặc định 0.2)
- `A total of 0 AC Limit violations`.
- Phân tích 64083 net, bỏ qua 4790: 2238 `assign`, 2205 không có driver, 321 hằng, 24 không có receiver, 2 PG (`reports/em/signal_em.rpt`, `.skipped_nets`).
- `IMPVAC-87`: `check_ac_limits` chưa hỗ trợ `delaycal_enable_si`.

**LEC netlist Innovus so với Genus** (Conformal 23.20, `equivalence_checking/v2/run_lec_pnr.sh` + `pnr_to_syn.do`)
- Golden: `synthesis/v2_runs/s4a_p3p4/outputs/sa_top_v2_dft.v`. Revised: `results/sa_top_postroute.v`. Thời gian chạy 27 s.
- **9050/9050 Equivalent** (294 PO + 8756 DFF), `6. Compare Results: PASS`.
- Unmapped: chỉ các latch ICG unreachable (golden 171, revised 169), khớp với chênh lệch key point 9414 / 9412 do CTS gộp/tách ICG.
- `2. Incomplete verification: Command "add ignore outputs" used` vì có `scan_out_0..8`. Đây là chủ ý: Innovus sắp xếp lại scan chain.

## L-55. LEC: Conformal không đọc được liberty LVT/HVT (`test_cell (LVT)`) (đã sửa)

- **Hiện tượng.** Lần đầu chạy `run_lec_pnr.sh`: `// Error: PARSE_ERROR: Parsing syntax error`, `syntax error near token 'LVT'`, `on line 139577 in file '.../v2_libs/slow_vdd1v0_basicCells_lvt.lib'`, dofile dừng ở dòng 16 (`read library`). Trước đó còn một lần hỏng `not found: .../synthesis/v2_runs/p3p4_u60_mvt/outputs/sa_top_v2_dft.v`, vì `flow_config.sh` gán `SYN_TAG=$RUN_TAG`, cùng lỗi như ở `run_pnr_v2.sh`.
- **Nguyên nhân.** Liberty LVT/HVT của PDK (và bản sao `v2_libs`) đặt tên scan test cell là `test_cell (LVT)` / `test_cell (HVT)`, mỗi file 48 chỗ. Genus và Innovus chấp nhận, Conformal chỉ nhận `test_cell ()`.
- **Cách sửa.**
  - `run_lec_pnr.sh` tạo bản sao trong thư mục work với `test_cell ()`, ngoài ra không đổi gì. PDK chỉ được đọc.
  - `SYN_TAG` được giữ lại trước khi source `flow_config.sh`.
- **Bằng chứng.** `equivalence_checking/v2/work/chain_lec.out`: `LEC_LIB lvt test_cell lines changed: 48`, `hvt ... 48`, `== lec rc=0 (27 s)`, `Equivalent 294 8756 9050`.

## Các ghi nhận nhỏ khi review floorplan (đã sửa trong script, không ảnh hưởng kết quả)

- `place_design` thử báo `IMPSP-9099` khi chưa nạp scan chain. Sửa bằng `read_def $SCANDEF` trước khi place, như v1 `04_place`.
- Gọi `read_db` lần 2 trong cùng session báo `IMPIMEX-7031`. Sửa bằng cách chạy mỗi DB trong một session riêng.
- `report_congestion -3d` đứng một mình báo `IMPSP-9110`. Phải dùng `-3d -hotspot`.
- `report_timing -group Async` báo `TA-201`, vì nhóm này do `time_design` tạo. `report_timing -format {endpoint slack}` báo `TCLCMD-981`. Thay bằng `report_timing -check_type recovery`.

## S5: import + floorplan (run `p3p4_u60`, 3.4 ns, UTIL 0.60)

| Stage | Kết quả |
|---|---|
| 01 import | 56270 instance / 498 port / 64365 net, 8 view, 0 `**ERROR` (sau L-29). `time_design -pre_place` WNS +0.369 ns, 0 vi phạm. CDC MET +9.506 / +2.895 ns |
| 01 ghi nhận | Recovery −4.572 ns (615 endpoint) do `rst_apb_n` fanout 615 / `rst_core_n` fanout 1229 chưa có buffer trước place. Kiểm lại sau `place_opt_design` (stage 04) |
| 02 floorplan | Core 590.60 × 589.95 µm, die 602.60 × 602.11 µm, util 59.99%. 498/498 pin hợp lệ (trái 67 / trên 67 / dưới 258 / phải 106). Thứ tự bit sửa theo L-31 |
| 02 review | 345 row (`mx`/`r0`), không cần well tap/endcap (LEF không có), scan 9 chain/8756 bit. `place_opt_design` thử (pin L-31) sau `place_detail` (L-32): WNS −0.007 ns / TNS −0.050 ns (16 path reg2reg), in2reg +0.130, reg2out +1.058, recovery +1.272 ns, DRV 0, density 47.13%, overflow 0% / 0%, hotspot 3D 0 |
| 03 power | Ring M11/M10 2.0/0.5/0.5 µm. Stripe M10 dọc + M11 ngang, mỗi lớp 30 cặp, 1.0 µm, pitch 20 µm. Follow-pin M1 173 rail/net, 47734 via/net. `check_drc` sạch sau từng bước (ring, M10, M11, follow-pin). `check_connectivity`: chỉ có 692 `IMPVFC-94` dangling ở 2 đầu rail tại mép core (v1: 406, về 0 ở stage 07) |
| 04 place | Scan 9 chain/8756 bit được reorder. Path group reg2reg weight 2/effort high. Hệ số RC pre-route cap 1.133–1.140 (`report_rc_factors` so với IQuantus high, áp trước `place_opt_design`). Sau `place_detail` + 33 tie cell: `check_place` 0. Setup FUNC WNS −0.005 / TNS −0.013 ns (7 path reg2reg), in2reg +0.025 ns, hold thấp nhất +0.014 ns, recovery +1.336 ns, DRV 0, overflow 0%, hotspot 0, 57272 inst |
| Multi-Vt (D10), lần 1 | Run `p3p4_u60_mvt_l36` (SVT + LVT + HVT, `VT=multi`). Bị L-36, số liệu không dùng. A/B ở dưới đo trên run này |
| 05 CTS A/B (run lỗi L-36) | Flow effort extreme, `opt_skew_ccopt extreme`, clock cell LVT, NDR 2W2S cho trunk M7/M8. A (CCOpt): skew clk 0.160 ns, insertion 0.42–0.58 ns, 56 buffer + 169 ICG, clock power 0.743 mW. B (flexible H-tree 4×4): skew 0.228 ns, insertion 0.46–0.69 ns, 73 buffer + 198 ICG, 0.899 mW. Người dùng chọn A |
| Multi-Vt, lần 2 (sau L-36) | Run `p3p4_u60_mvt`, chạy lại 01→06. Stage 04: setup WNS +0.038 ns, hold −0.002 ns, 56877 inst. CTS A: setup 0.000, skew clk 0.234 ns, insertion 0.424–0.658 ns, 60 buffer + 169 ICG, Vt SVT/LVT/HVT 29335/27007/318. 05h: setup +0.001 ns, hold +0.029 ns, 57946 inst |
| 06 route (sau L-35) | Clock ECO: DRC clock 1113 → 0. `globalRoute`: overflow 0.00% / 0.00%, hotspot max 0.44. Sau detail: DRC 1, setup +0.062 ns, hold +0.019 ns, max_tran 20 net. Sau opt + `route_eco -fix_drc`: **DRC 0, open 0, setup +0.039 ns, hold +0.028 ns**, recovery +1.416 ns, removal +0.035 ns, max_tran 1 net (−0.002 ns), 58487 inst, wire 861048 µm. Antenna còn 6 vi phạm / 2 net clock |
| 06 route + ECO antenna (L-37) | `logs/06_route.log1`, 1248 s. Antenna 6 → 2 → 0 (route lại, rồi 2 buffer `CLKBUFX4LVT`). **DRC 0, open 0, antenna 0, DRV 0. Setup +0.046 ns, hold +0.029 ns** ở mọi view, recovery +1.356 ns, removal +0.029 ns, 58618 inst, wire 861606.695 µm |
| 07 finish | 75429 filler. DRC 0, connectivity + PG sạch, antenna 0, OAI32X1* 0. Setup +0.046 / hold +0.029 ns, DRV 0. 58618 std cell / 162436.662 µm², Vt SVT/LVT/HVT 23400/27707/7511. Power vectorless 11.829 mW (clock 0.722 mW). Metal density: 1055 cửa sổ < min (chưa metal fill). GDS merge 3 Vt, 22 lần `IMPOGDS-4003` (cấu trúc LVT trùng) |
| PVS DRC + L-38/L-39 | Clock hạ xuống M3–M5, NDR `min_cut 2`, stage 06v (31 net signal tối đa M5) + opt DRV. Bản cuối: Innovus DRC/open/antenna/DRV 0, setup +0.015 ns, hold +0.007 ns, skew clk 0.169 ns, clock 0.828 mW, total 12.015 mW, 59094 std cell. PVS DRC trước fill: **14** lỗi, chỉ density (METAL1..11.D.1, OXIDE.D.1/D.2), 0 lỗi via stack |
| PVS LVS (L-42, L-43) | Netlist PG 258 module (bỏ 181 stub), 2 module CG rỗng đưa vào `lvs_delete_cell`. GDS stream lại bằng stage 07s với LEF LVT/HVT đã sửa FOREIGN. **LVS MATCH**: 510,190 device, 178,389 net, 498 pin, ERC rỗng, 343 s |
| PVS DRC + LVS có lớp Vt (L-44) | 06v: 4 `INVX6LVT` thành `INVX6`, 6 điểm via stack. 07: 5245 `FILL1LVT` + 418 `FILL1HVT` ở khe cùng Vt. Setup +0.018 / hold +0.015 ns, DRV 0, 11.926 mW, 57977 std cell / 161576.874 µm². PVS DRC trước fill 14 (density), **sau fill 2 (`OXIDE.D.1/D.2`)**, 0 lỗi Vt và via stack. **LVS MATCH**: 505,826 device, 176,207 net, 498 pin. Antenna PVS 105 (L-41, còn mở) |
| Signoff PVS sạch (L-41, L-45) | 06v: 16 `ANTBUF` (BUFX2) trên các net antenna, thêm 1 vòng sửa 3 điểm via stack. 07: 199534 DECAP2 làm fill Oxide. Setup +0.014 / hold +0.007 ns, 11.933 mW, 57993 std cell / 161604.234 µm². **PVS DRC sau fill 0 lỗi**. Antenna `DIODE=cont` **0** (deck PDK 93, waiver W-ANT-1, L-41). **LVS MATCH**: 505,892 device, 176,239 net |

## S4: kết quả trên netlist chốt `s4a_p3p4` (3.4 ns, PLE rcworst)

| Hạng mục | Tool | Kết quả |
|---|---|---|
| S4a synth + DFT | Genus 23.1, PLE (LEF + QRC rcworst) | clk WNS 0 / TNS 0, pclk +3008 ps, 209036 µm², 12.85 mW, 8756 flop, 171 ICG (TE = `scan_en`), 0 vi phạm DFT |
| S4b ATPG | Modus 20.1, `synthesis/v2/atpg_v2.tcl` | 9 chain OK. Stuck-at **TCov 99.86% / ATCov 99.97%**. Transition **TCov 96.63% / ATCov 96.74%** (testmode). 852 sequence (1 chain + 396 stuck-at + 455 transition), 726 s |
| S4c pattern sim | Xcelium 23.09, `synthesis/v2/run_pattern_sim.sh` | chain 8756, stuck-at 3591606, transition 3983980 compare, **0 miscompare** |
| S4c GLS zero delay | Xcelium 23.09, `tb/v2/run_gls.sh` (TB S3, `define GLS`) | **39/39 PASS** (13 test × 3 seed), sau khi sửa L-27 |
| S4d công suất | GLS TCF (`t_power`, clk 3.4 ns) + Genus `read_tcf` (Joules) | **14.56 mW** (vectorless 12.85 mW). 28.46 GOPS (75.6% mức sử dụng, peak 37.65 GOPS), **1.95 TOPS/W**. Trước PnR, chưa có cây clock (L-28) |
| S4e LEC | Conformal 23.2, dofile `write_do_lec` | **PASS**: RTL → fv_map 78/78 module, fv_map → netlist 9050/9050 |

## S3: kết quả cổng freeze (RTL cuối)

| Gate | Tool | Kết quả |
|---|---|---|
| G1 lint | xrun 23.09 / VCS `+lint=all` / SpyGlass `lint_rtl` | 0E 0W / 0 / 0 error 0 warning |
| G2 regression | VCS + URG | **65/65 PASS** (13 test × seed 1..5), 0 assertion fail |
| G3 X-prop | Xcelium `-xprop F` | 13/13 PASS, 0 assertion fail |
| G4 CDC | Conformal CCD `cdc_def_rs` | clk→pclk 165/165, pclk→clk 441/441 Pass. Waiver W1–W3 |
| G4 CDC | SpyGlass (sau khi bật license) | `cdc_verify_struct` 0 error. `cdc_verify` 4 error đều có waiver (W2, W4). `rdc_verify_struct`: 1709 `Ar_resetcross01`, tất cả đều là reset sang datapath không reset (= W3) |
| G5 DFT | Genus 23.1, `synthesis/v2/syn_dft.tcl` | 0 vi phạm DFT, 100% scannable (8756 flop), 9 chain (8 × 1017–1018 clk, 1 × 617 PCLK), 172/172 ICG có SE nối `scan_en` |
| G6 synth | Genus 23.1, 2.4 ns, effort high | clk WNS 0, pclk +4353 ps, TNS 0, 170121 µm², 7.70 mW. Latch duy nhất là 172 ICG, không multidriven. Unloaded: `PADDR[1:0]` (word), `ps_in` hàng 0 (hằng) |
| G7 LEC | Conformal LEC 23.2, dofile `write_do_lec` | **PASS**: RTL → fv_map 78/78 module, fv_map → netlist scan 9050/9050 điểm (L-25) |
| G8 | review spec so với RTL | `docs/SPEC_v2.md` đã cập nhật: module, port `scan_en`, ICG, chain, MAC arch, CDC |

Coverage (URG, 65 test, chỉ tính DUT):

| Score | Line | Cond | Toggle | Branch | Assert | Group |
|---|---|---|---|---|---|---|
| 99.76 | 99.78 | 99.95 | 98.83 | 100.00 | 100.00 (30 assert, 15/15 cover) | 100.00 |

Phần chưa phủ, tất cả đều do cấu trúc:
- **Toggle:** `sa_array g_row[0].g_col[*].ps_i[18:0]` (partial sum vào hàng 0, buộc bằng 0).
- **Cond:** `sa_csr_apb` dòng 118, `PSEL && PENABLE` ở tổ hợp `PSEL = 0, PENABLE = 1`. Đây là input sai giao thức APB.
- **Line:** `sa_core` dòng 155 và 210. Đây là thân vòng `for` dịch dữ liệu trong skew/deskew. Ở instance có độ trễ 1 thì vòng lặp chạy 0 lần (`r = 1`, `D = 1`).

## Các phát hiện khác khi port

- `gpdk045_v_6_0/soce/streamOut.map` của PDK chỉ map tới Metal9/Via8. Nếu dùng map này, ring và stripe M10/M11 sẽ mất khỏi GDS. Flow dùng `physical_design/config/streamOut_gpdk045*.map` (Metal10 = 152, Via9 = 151, Metal11 = 162, Via10 = 161, khớp `gpdk045.layermap` và `pvlDRC.rul`/`pvlLVS.rul`). Ring và stripe giữ ở M10/M11.
- `gsclib045/qrc/qx/gpdk045.tch` là file mã hóa, không kiểm được layer bên trong. Các `qrcTechFile` của `gpdk045_v_6_0` (typical/rcworst/rcbest) có `metal10_conn` và `metal11_conn`, sẽ dùng cho MMMC ở Phase 2.
