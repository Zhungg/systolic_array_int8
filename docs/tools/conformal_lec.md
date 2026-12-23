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
