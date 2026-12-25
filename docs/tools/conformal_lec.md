# Conformal LEC

- **Phiên bản:** Conformal 23.20 (`/opt/eda/cadence/CONFRML232/bin/lec`). Chạy bằng `lec -xl -nogui`.
- **Dùng ở:**
  - S0: thử tool.
  - S3: gate G7.
  - S4 trở đi: chạy lại sau mỗi lần netlist thay đổi.
- **File:**
  - `equivalence_checking/v2/run_lec_v2.sh`.
  - Dofile do Genus sinh: `synthesis/v2_runs/dft_p2p4/outputs/rtl_to_final.do` và `fv_map_to_final.do`.

## Lệnh

```bash
CLK_PERIOD=2.4 STEPS=rtl_to_final bash equivalence_checking/v2/run_lec_v2.sh
# bên trong, chạy từ thư mục synth (dofile dùng đường dẫn tương đối fv/sa_top, outputs/):
lec -xl -nogui -dofile outputs/rtl_to_final.do </dev/null > equivalence_checking/v2/work/rtl_to_final.console 2>&1
```

Dofile được sinh trong Genus (`synthesis/v2/syn_dft.tcl`):

```tcl
write_do_lec -golden_design rtl    -revised_design outputs/sa_top_v2_dft.v -logfile lec_rtl_to_final.log    > outputs/rtl_to_final.do
write_do_lec -golden_design fv_map -revised_design outputs/sa_top_v2_dft.v -logfile lec_fv_map_to_final.log > outputs/fv_map_to_final.do
```

Ràng buộc trong dofile lấy từ `define_test_signal -lec_value`:
- `add_pin_constraints 0 {scan_en}` và `0 {test_mode}`, đặt cho cả golden lẫn revised.
- `add_ignored_outputs {scan_out_0..8} -revised`.

## Kết quả

PASS. Xem L-25 trong `docs/PNR_LOG_vi.md`. Bản thử đầu dùng dofile tự viết, map theo tên, nên fail vì Genus đã gộp flop (GLO-42).

## S4e: LEC trên netlist chốt `s4a_p3p4` (3.4 ns, PLE)

`run_lec_v2.sh` nhận thêm `RUN_TAG`. Mặc định vẫn là `dft_p<period>`. Console ghi vào `equivalence_checking/v2/work/<RUN_TAG>/`.

```bash
CLK_PERIOD=3.4 RUN_TAG=s4a_p3p4 bash equivalence_checking/v2/run_lec_v2.sh
# bên trong, chạy lần lượt trong synthesis/v2_runs/s4a_p3p4:
lec -xl -nogui -dofile outputs/rtl_to_final.do    </dev/null > equivalence_checking/v2/work/s4a_p3p4/rtl_to_final.console 2>&1
lec -xl -nogui -dofile outputs/fv_map_to_final.do </dev/null > equivalence_checking/v2/work/s4a_p3p4/fv_map_to_final.console 2>&1
```

| Dofile | Thời gian | Kết quả (trích console) |
|---|---|---|
| `rtl_to_final.do` | 1036 s | `Hierarchical compare : Equivalent`, `Total Equivalent modules = 78`, `Not-mapped DFF/DLAT is detected: no`, `LEC Comparison PASS` |
| `fv_map_to_final.do` | 69 s | 9050/9050 Equivalent (294 PO + 8756 DFF), `0 Non-equivalent point(s) reported`, `6. Compare Results: PASS` |

## S7f: LEC netlist sau route so với netlist Genus (L-55)

```bash
RUN_TAG=p3p4_u60_mvt bash equivalence_checking/v2/run_lec_pnr.sh
# bên trong (thư mục equivalence_checking/v2/work/pnr_p3p4_u60_mvt):
sed "s/test_cell (LVT)/test_cell ()/" physical_design/v2_libs/slow_vdd1v0_basicCells_lvt.lib > slow_vdd1v0_basicCells_lvt_lec.lib   # và hvt
lec -xl -nogui -dofile equivalence_checking/v2/pnr_to_syn.do </dev/null > lec.console 2>&1
```

Nội dung `pnr_to_syn.do` (đường dẫn truyền qua biến môi trường):

```
read library -liberty -both $LIB_SVT $LIB_LVT $LIB_HVT
read design -verilog95 -golden  -root sa_top $NET_SYN      // synthesis/v2_runs/s4a_p3p4/outputs/sa_top_v2_dft.v
read design -verilog95 -revised -root sa_top $NET_PNR      // results/sa_top_postroute.v
set flatten model -seq_constant ; set flatten model -seq_constant_x_to 0 ; set flatten model -gated_clock
add pin constraints 0 scan_en -both ; add pin constraints 0 test_mode -both
add ignored outputs scan_out_0 ... scan_out_8 -both
set system mode lec ; add compared points -all ; compare
report compare data -summary ; report verification
```

| Lần | Kết quả |
|---|---|
| 1 | `not found: .../synthesis/v2_runs/p3p4_u60_mvt/...` (do `flow_config.sh` gán `SYN_TAG`) |
| 2 | `PARSE_ERROR ... syntax error near token 'LVT'` (liberty LVT) |
| 3 | 27 s, **9050/9050 Equivalent** (294 PO + 8756 DFF), `6. Compare Results: PASS`; unmapped chỉ có latch ICG unreachable (171 / 169) |
