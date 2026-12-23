# Conformal Constraint Designer (CCD): CDC cấu trúc

- **Phiên bản:** `Version 23.20-p100 (23-Nov-2023)`. Đường dẫn `/opt/eda/cadence/CONFRML232/bin/ccd`, chưa có trong PATH, script tự thêm vào.
- **License:** `Conformal_Constraint_Designer` và `Conformal_Constraint_Dsgnr_XL` checkout không được. `Conformal_Cnstrnt_Dsgnr_L_LL` checkout được, và đủ để chạy rule set CDC ở chế độ structural.
- **Dùng ở:** S3, gate G4. Đây là phương án dự phòng, vì SpyGlass thiếu `Advanced_CDC`.
- **File:**
  - `ccd/run_ccd.sh`
  - `ccd/sa_top_cdc.sdc` (clock async, chỉ dùng cho CDC)
  - `ccd/CDC_REVIEW.md` (kết quả và waiver)

## Lệnh

```bash
bash ccd/run_ccd.sh
# bên trong:
ccd -nogui -dofile cdc.do </dev/null > ccd.log 2>&1
```

`cdc.do` do script sinh ra:

```
set log file ccd_session.log -replace
read design <rtl files> -verilog2k -root sa_top
read sdc ccd/sa_top_cdc.sdc
set system mode verify
report clock groups > clocks.rpt
commit clock
add rule set -file ccd_default_cdc_ruleset.tcl
run rule check cdc_def_rs
report rule check cdc_def_rs -verbose -status fail > cdc_fail.rpt
report rule check cdc_def_rs -verbose > cdc_all.rpt
report rule check cdc_def_rs > cdc_summary.rpt
exit -force
```

## Kết quả

| | clk→pclk | pclk→clk |
|---|---|---|
| Lần đầu | 6 Fail / 170 | 1602 Fail / 1999 |
| Sau khi sửa RTL (L-20) | **0 Fail / 165** | **0 Fail / 441** |

Còn lại là convergence (60 + 7) và RDC sang datapath không reset (43392). Tất cả đã review, có waiver W1–W3 trong `ccd/CDC_REVIEW.md`.

Chưa chạy chế độ `analysis_mode functional` (formal). Chế độ này cần license XL.
