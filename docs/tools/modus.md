# Modus DFT Software Solution (ATPG)

- **Phiên bản:** `Version 20.10-p006_1, built Aug 20 2020` (TDA-014 trong log). License `Modus_common_ui` (TFW-119).
- **Môi trường trên Alma** (giống v1, xem L-03 trong `docs/PNR_LOG_vi.md`):
  - `source ~/modus_env.sh`. Không source `flow_config.sh`, vì nó nạp lại `~/.bashrc` và làm mất `modus.lic`, dẫn tới TDA-011.
  - `unset DISPLAY`: chạy framework dòng lệnh, không có GUI Qt.
  - `QF_TCL_PATH=~/eda_overlay/modus201_tcl`: bản Tcl đã sửa stub, tạo bằng `synthesis/modus_overlay.sh`, nằm ngoài repo.
  - `QF_LD_LIBRARY_PATH="$T/tb/openmpi/lib:$T/tcltk/install/lib:$T/lib/64bit/RHEL/RHEL7:$M/oa_v22.60.030/lib/linux_rhel60_64/opt"` với `M=/opt/eda/cadence/MODUS201`, `T=$M/tools.lnx86`.
  - `timeout` bọc lệnh, vì khi gặp lỗi Tcl Modus đứng chờ ở prompt.
- **Tài liệu lệnh dùng để kiểm cú pháp:** `/opt/eda/cadence/MODUS201/doc/Modus_CommandHelp/<lệnh>.html`. Đã đọc cho `create_logic_delay_tests`, `build_faultmodel` (`-includedynamic yes|no`, mặc định `yes`), `create_scanchain_tests` và `report_fault_statistics`.

## S4b: ATPG stuck-at + transition trên netlist scan v2

### File

| File | Vai trò |
|---|---|
| `synthesis/v2/run_atpg_v2.sh` | Driver. Dựng môi trường như trên, `cd synthesis/v2_runs/<RUN_TAG>`, chạy `modus -file <MODUS_TCL>`. |
| `synthesis/v2/atpg_v2.tcl` | Flow Modus của v2. Dựa trên template Genus `test_scripts/runmodus.atpg.tcl`; phần khác template ghi ở đầu file. |
| `synthesis/v2/write_atpg_from_db.tcl` | Sinh lại `test_scripts/` từ Genus DB mà không synth lại (chỉ `read_db` và `write_dft_atpg`). |
| `<run>/test_scripts/sa_top.test_netlist.v`, `sa_top.FULLSCAN.pinassign` | Đầu vào, do Genus `write_dft_atpg` tạo. |

### Lệnh chạy

```bash
# 0. (chỉ cho run G5 dft_p2p4, được tạo trước khi syn_dft.tcl có write_dft_atpg)
cd synthesis/v2_runs/dft_p2p4
DB=outputs/sa_top_v2_dft.db genus -no_gui -batch -files ../../v2/write_atpg_from_db.tcl \
    -log logs/genus_wratpg </dev/null > logs/wratpg_console.log 2>&1
#    trong file: read_db $::env(DB) ; write_dft_atpg -library $::env(SIM_LIB_FUNC)
#    -> test_scripts/{runmodus.atpg.tcl, sa_top.FULLSCAN.pinassign, sa_top.test_netlist.v,
#                     run_fullscan_sim, run_fullscan_sim_sdf}

# 1. ATPG
RUN_TAG=dft_p2p4 MODUS_TCL=$PWD/synthesis/v2/atpg_v2.tcl bash synthesis/v2/run_atpg_v2.sh
#    bên trong: timeout 7200 modus -file $MODUS_TCL </dev/null > logs/modus_atpg_v2.log 2>&1
```

### Pin assign (Genus sinh, dùng nguyên bản)

```
assign pin=test_mode  test_function= +TI;   # giữ 1 trong test mode
assign pin=rst_n      test_function= +SC;   # reset giữ ở mức không tác động (1)
assign pin=PRESETn    test_function= +SC;
assign pin=scan_en    test_function= +SE;   # shift_enable, mức cao
assign pin=clk        test_function= -ES;   # clock scan, xung dương
assign pin=PCLK       test_function= -ES;
assign pin=scan_in_<i> test_function= SI<i>;  assign pin=scan_out_<i> test_function= SO<i>;   # i = 0..8
```

### Lệnh từng bước trong `atpg_v2.tcl`, chép nguyên văn

```tcl
set_db workdir ./test_scripts
set WORKDIR [get_db workdir]
set_option stdout summary
set ::env(CDS_LIC_REPORT) yes
set_db stop_on_severity error
file delete -force $WORKDIR/tbdata
file delete -force $WORKDIR/testresults

# 1. logic model
build_model -cell sa_top -techlib $::env(SIM_LIB_FUNC) \
    -designsource $WORKDIR/sa_top.test_netlist.v -allowmissingmodules no -messagecounteach 100
#    SIM_LIB_FUNC = /home/EDA/PDK/GPDK45/gsclib045_all_v4.8/gsclib045/verilog/slow_vdd1v0_basicCells.v

# 2. test mode + kiểm tra cấu trúc scan
build_testmode -testmode FULLSCAN -assignfile $WORKDIR/sa_top.FULLSCAN.pinassign -modedef FULLSCAN
report_test_structures -testmode FULLSCAN -reportscanchain all
verify_test_structures -messagecount TSV-016=10,TSV-024=10,TSV-315=10,TSV-027=10 -testmode FULLSCAN

# 3. fault model: stuck-at (static) + transition (dynamic)
build_faultmodel -includedynamic yes

# 4. test toàn vẹn scan chain
create_scanchain_tests -experiment sa_chain -testmode FULLSCAN
write_vectors -inexperiment sa_chain -testmode FULLSCAN -language verilog -scanformat parallel
commit_tests  -inexperiment sa_chain -testmode FULLSCAN

# 5. stuck-at
create_logic_tests -experiment sa_static -testmode FULLSCAN
write_toggle_gram  -experiment sa_static -testmode FULLSCAN
write_vectors -inexperiment sa_static -testmode FULLSCAN -language verilog -scanformat parallel
commit_tests  -inexperiment sa_static -testmode FULLSCAN
report_fault_statistics -testmode FULLSCAN

# 6. transition (delay test, option clocking mặc định: -dynseqfilter không đặt;
#    log không in kiểu launch nên chưa xác nhận LOC hay LOS)
create_logic_delay_tests -experiment sa_dynamic -testmode FULLSCAN
write_vectors -inexperiment sa_dynamic -testmode FULLSCAN -language verilog -scanformat parallel
commit_tests  -inexperiment sa_dynamic -testmode FULLSCAN
report_fault_statistics -testmode FULLSCAN
```

Khác với template Genus:
1. `-allowmissingmodules no` (template để `yes`): mọi cell phải có model.
2. `-includedynamic yes`: thêm fault transition (template để `no`, chỉ stuck-at).
3. Thêm `create_scanchain_tests` và `create_logic_delay_tests`.
4. Mỗi experiment đều được `write_vectors` rồi `commit_tests`, để coverage cộng dồn sang bước sau.
5. Thêm `report_fault_statistics` sau mỗi commit.

### Kết quả: run `dft_p2p4` (netlist G5, 2.4 ns, không PLE)

Log từng lệnh nằm ở `synthesis/v2_runs/dft_p2p4/test_scripts/testresults/logs/log_<lệnh>_*`. Log console: `logs/modus_atpg_v2.log`. Tổng thời gian chạy 1292 s.

| Bước | Kết quả (trích từ log) |
|---|---|
| `build_model` | 393,006 block, 67,278 instance cell. Cảnh báo: `TEI-239 [Severe]` (UDP `altos_dff_sr_1` được mô hình lạc quan), `TEI-110` ×4 (pin `v` của UDP không nối). |
| `build_testmode` / `verify_test_structures` | `TTM-357: There are 9 scan chains which are controllable and observable.` Không có ERROR. |
| `create_scanchain_tests` | 1 sequence Scan. |
| `create_logic_tests` (sa_static) | 378 sequence. Static testmode: 482641 fault, tested 481910, redundant 498, untested 233. **TCov 99.85% / ATCov 99.95%**. CPU 3:45, elapsed 4:57. |
| `create_logic_delay_tests` (sa_dynamic) | 447 sequence. Dynamic testmode: 460924 fault, tested 446906, redundant 473, untested 13545. **TCov 96.96% / ATCov 97.06%**. CPU 14:40, elapsed 15:03. |
| `report_fault_statistics` (cuối) | Total Static 99.96 / 99.96 (testmode / global ATCov). Total Dynamic 97.06 / 92.71. PI Dynamic 5.82%, PO Dynamic 2.97%. |
| Toàn bộ | `TBM-099`: switching > 30% trong testmode (công suất khi test trên tester). |

Sau khi có pattern transition, static tăng lên 481971 tested, **TCov 99.86% / ATCov 99.96%**.

Nhận xét:
- Stuck-at ATCov 99.96% đạt mục tiêu ≥ 99% (mức 99.3–99.99% cho sản phẩm nhiều chip).
- Fault transition ở PI/PO gần như không test được: PI 22/378, PO 18/606. Giả thuyết, chưa kiểm chứng: pattern mặc định không cho PI chuyển trạng thái trong chu kỳ launch, và không đo PO ở nhịp at-speed. Chưa đặt `-allowedpitransitions`. Sẽ kiểm bằng `report_faults` khi chạy lại trên S4a.
- Global dynamic 92.71% thấp hơn testmode 97.06%, vì có 21598 fault dynamic không thuộc testmode FULLSCAN.
- `TEI-239`: lệnh tạo pattern có option `-latchsimulation pessimistic`, nhưng chưa dùng. Trên netlist chốt `s4a_p3p4` không còn cảnh báo này.
- File Verilog để mô phỏng pattern (S4c): `test_scripts/testresults/verilog/VER.FULLSCAN.<exp>.mainsim.v` và `.data.*.verilog`, cùng script `test_scripts/run_fullscan_sim`.

### Kết quả: run `s4a_p3p4` (netlist chốt: 3.4 ns, PLE rcworst) — bản chính thức

Lệnh chạy giống hệt run trên, chỉ đổi tag:

```bash
RUN_TAG=s4a_p3p4 MODUS_TCL=$PWD/synthesis/v2/atpg_v2.tcl bash synthesis/v2/run_atpg_v2.sh
```

Thư mục `test_scripts/` do `syn_dft.tcl` sinh ra ngay khi synth (`write_dft_atpg`), không cần bước 0. Tổng thời gian chạy 726 s.

| Bước | Kết quả (trích từ log) |
|---|---|
| `build_model` | 347,123 block, 56,270 instance cell. Cảnh báo: `TEI-110` ×3. Không còn `TEI-239`, vì netlist này không dùng cell có UDP `altos_dff_sr_1`. |
| `build_testmode` / `verify_test_structures` | `TTM-357: There are 9 scan chains which are controllable and observable.` Không có ERROR. |
| `create_scanchain_tests` | 1 sequence Scan. |
| `create_logic_tests` (sa_static) | 396 sequence. Static testmode: 413143 fault, tested 412540, redundant 467, untested 136. **TCov 99.85% / ATCov 99.97%**. Elapsed 2:57. |
| `create_logic_delay_tests` (sa_dynamic) | 455 sequence. Dynamic testmode: 391494 fault, tested 378302, redundant 442, untested 12750. **TCov 96.63% / ATCov 96.74%**. Global 91.58% / 91.68%. CPU 8:01, elapsed 8:13. |
| `report_fault_statistics` (cuối) | Total Static 99.97 / 99.97. Total Dynamic 96.74 / 91.68. PI Dynamic 5.82%, PO Dynamic 2.97%, không đổi so với run 2.4 ns. |
| Toàn bộ | `TBM-099`: switching > 30%. |

Sau khi có pattern transition, static đạt 412562 tested, untested 114, **TCov 99.86% / ATCov 99.97%**. Tổng cộng 852 sequence: 1 chain, 396 stuck-at, 455 transition.

### Còn làm
- Kiểm giả thuyết về fault PI/PO dynamic bằng `report_faults`, và thử `-allowedpitransitions`.
- Mô phỏng pattern (S4c): `run_fullscan_sim`, parallel, không SDF.
