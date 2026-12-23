# CDC review, sa_top v2 RTL (gate G4)

- **Tool:** Conformal Constraint Designer 23.20-p100 (license `Conformal_Cnstrnt_Dsgnr_L_LL`), rule set `cdc_def_rs`, chế độ `structural`.
- **Chạy bằng:** `ccd/run_ccd.sh`. Clock intent nằm trong `ccd/sa_top_cdc.sdc`: clk 2.4 ns và pclk 10 ns, hai nhóm asynchronous, `test_mode = 0`.

## Kết quả sau khi sửa (L-20)

| Rule | Số lần xuất hiện | Kết quả |
|---|---|---|
| `cdc_checks/cdc_clk->pclk` | 165 | **165 Pass** |
| `cdc_checks/cdc_pclk->clk` | 441 | **441 Pass** |
| `cdc_checks/*unclocked*` | 0 | Pass |
| `setrst_checks/set_reset_for_clk`, `_pclk` | 1, 1 | Pass |
| `conv_checks/convergence_in_clk` | 60 | Fail, đã review, waiver W1 |
| `conv_checks/convergence_in_pclk` | 7 | Fail, đã review, waiver W2 |
| `sr_sync_crossing_check/sr_sync_clk->clk` | 43392 | Fail, đã review, waiver W3 |

Trước khi sửa: clk→pclk có 6 Fail, pclk→clk có 1602 Fail. Xem L-20 trong `docs/PNR_LOG_vi.md`.

## Waiver

**W1. Hội tụ trong domain clk của `enable_s` với `cfg_req_s` và `cmd_req_s`.**
- **Điểm cuối:** datapath postproc, outbuf, `cfg`/`cfg_ack_tgl`, các bộ đếm perf, `err`.
- **Lý do:** đây là các điều khiển độc lập do phần mềm đặt: enable, commit, command. Không có yêu cầu thứ tự giữa chúng.
  - Nếu hai tín hiệu được đồng bộ lệch nhau 1 chu kỳ, kết quả vẫn đúng theo spec. Commit chỉ áp khi core idle, bất kể `enable`. Command được thực hiện ở chu kỳ `cmd_go`, bất kể stall.
  - Không có bus nào cần các bit này đến cùng lúc.

**W2. Hội tụ trong domain PCLK của `cfg_ack_s`, `cmd_ack_s` và `err_s[1:0]`.**
- **Điểm cuối:** `PRDATA` (STATUS), `PREADY`, `PSLVERR`, các thanh ghi shadow (khóa ghi khi pending) và `irq`.
- **Lý do:** mỗi bit là một trạng thái độc lập: pending, command busy, từng lỗi sticky. Lệch 1 chu kỳ PCLK giữa các bit chỉ làm một bit hiện sớm hoặc muộn 1 chu kỳ. Mỗi bit đều tự đúng.
- **Lưu ý cho phần mềm:** ngay sau một lần ghi W1C (`PREADY` lên), bit lỗi có thể còn hiện thêm tối đa 1 lần đọc STATUS. Hiện tượng này chỉ xảy ra trên silicon. Trong mô phỏng không có metastability nên không thấy.

**W3. RDC từ flop có reset sang flop datapath không reset.**
- **Ví dụ:** `a_bank_q`/`a_v_q` tới `p_q` trong PE, cùng domain clk.
- **Lý do:** đây là quyết định của spec (§8): datapath không reset. Khi reset assert bất đồng bộ, flop datapath có thể bị metastable. Giá trị của chúng không được dùng cho tới khi một hàng valid đi tới, mà bit valid thì có reset về 0. Như vậy không có quyết định điều khiển nào đọc dữ liệu datapath ngay sau reset.
- **Kiểm chứng:** SVA Z1 (không có X ở `c_data` khi `c_valid`) và test `t_reset_mid` (reset giữa chừng theo 3 kiểu × 4 trạng thái, sau đó chạy lại và kiểm bit-exact).

## Bộ đồng bộ reset (SpyGlass `Reset_check07`)

`rst_any_n = rst_n & PRESETn` là cổng AND đặt trước cả hai `sa_rst_sync` (reset chéo, spec §7). Cổng AND này chỉ ghép hai pin reset sơ cấp:
- Assert vẫn bất đồng bộ. Không có glitch giả, vì chỉ cần một input xuống 0 là ra 0.
- Deassert vẫn được đồng bộ 2 tầng trong từng domain.

Waiver này có lý do.

## SpyGlass

Chạy `spyglass/run_spyglass.sh` (SpyGlass V-2023.12-SP1, GuideWare `block/rtl_handoff`):
- `lint/lint_rtl`: 0 error, 0 warning.
- `cdc_verify_struct`/`cdc_verify` còn `Reset_sync04` ("rst_n/PRESETn synchronized at least twice", trỏ vào `sync_ff1` của `sa_sync2`). Mỗi domain chỉ có 1 bộ đồng bộ reset (`u_rst_core`, `u_rst_apb`); `sa_sync2` đồng bộ dữ liệu, có reset async từ `rst_core_n`/`rst_apb_n` đã đồng bộ. CCD `set_reset_for_clk/pclk` Pass. Coi là báo nhầm (chưa xem được rule chi tiết vì các rule CDC chính không chạy).
- **License `Advanced_CDC` / `cdc_adv_checker` / `rdc_adv_checker` không có.** Các rule CDC chính bị bỏ qua (`Ac_sync01/02`, `Ac_unsync01/02`, `Ac_conv01..04`, `Ac_glitch03`, `Ac_cdc01a`, `Ar_resetcross01`) và báo `Ac_license01`. Vì vậy SpyGlass chỉ dùng cho lint và reset integrity. CDC cấu trúc dùng Conformal CCD.
