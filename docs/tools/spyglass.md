# SpyGlass (Synopsys)

- **Phiên bản:** `SpyGlass V-2023.12-SP1`. Nằm ở `/opt/eda/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME`, đã có trong PATH.
- **License:** `SNPSLMD_LICENSE_FILE=27080@<license_server>`, chỉ đặt trong script chạy. `~/.bashrc` trỏ tới 27001@<old_license_server>, server này down (L-12).
  - **Không có feature `Advanced_CDC`, `rdc_adv_checker`, `save_restore`.**
- **Dùng ở:** S3, gate G1 (lint) và G4 (thử CDC).
- **File:**
  - `spyglass/run_spyglass.sh`: sinh `sa_top.prj` rồi chạy từng goal.
  - `spyglass/sa_top.sgdc`: clock, reset, `set_case_analysis test_mode 0`, domain của từng port.

## Lệnh

```bash
bash spyglass/run_spyglass.sh                       # mọi goal
GOALS="lint/lint_rtl" bash spyglass/run_spyglass.sh
# bên trong, cho từng goal:
spyglass -project sa_top.prj -batch -goals "<goal>" </dev/null > sg_<goal>.log 2>&1
```

Nội dung `sa_top.prj`, do script sinh ra:
- `set_option projectwdir`
- `read_file -type verilog` cho từng file trong `rtl/filelist_v2.f`
- `read_file -type sgdc`
- `set_option top sa_top`
- `set_option language_mode verilog`
- `set_option enableSV09 yes`
- `set_option active_methodology $SPYGLASS_HOME/GuideWare/latest/block/rtl_handoff`

Report nằm ở `spyglass/work/sa_top/sa_top/<goal>/spyglass_reports/moresimple.rpt`.

## Kết quả

| Goal | Lần đầu | Sau khi sửa |
|---|---|---|
| `lint/lint_rtl` | 0 error, 11 warning: W216 `k[9:0]` ×2, W415a `PRDATA` gán nhiều lần ×8, W528 `ob_overflow` không ai đọc | **0 error, 0 warning** |
| `cdc/clock_reset_integrity` | `Reset_check07` (AND trên reset, có waiver, xem `ccd/CDC_REVIEW.md`), `Ac_license01` | như cũ |
| `cdc/cdc_verify_struct`, `cdc/cdc_verify`, `rdc/rdc_verify_struct` | Rule chính không chạy được: `Ac_license01 ... not run due to unavailability of Advanced_CDC license feature` | không dùng được, CDC chuyển sang Conformal CCD |

## Lỗi đã gặp

- **Lần chạy đầu** bị `project file 'sa_top_sg.prj' does not exist` (SpyGlass Exit Code 7). Nguyên nhân là file `.prj` có lệnh `new_project`, mà lệnh này chỉ dùng trong `sg_shell`. Sửa bằng cách dùng `set_option projectwdir`.
- **Thiếu license `Advanced_CDC`.** Xem L-22 trong `docs/PNR_LOG_vi.md`.
