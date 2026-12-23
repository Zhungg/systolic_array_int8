# VPLAN v2: sa_top (8×8 INT8 systolic array, MAC_ARCH = 0)

Kế hoạch kiểm chứng cho S3. Tài liệu này ghi **cần kiểm cái gì** và **coi là xong khi nào**. Cách hiện thực nằm trong `tb/v2/`.

- Nguồn yêu cầu: `docs/SPEC_v2.md`. Mỗi mục bên dưới trỏ về mục tương ứng trong spec.
- Môi trường: VCS (SystemVerilog, `-cm line+cond+tgl+fsm+branch+assert`), URG để gộp coverage, Xcelium cho GLS (S10).
- TB viết bằng SystemVerilog class nhẹ, **không dùng UVM** (chốt 2026-12-23, trọng tâm dự án là backend).
- Không có tool formal (Jasper không có trên máy). CDC/RDC cấu trúc kiểm bằng Spyglass CDC (Conformal CDC dự phòng), **trước khi freeze RTL** (G4).
- File: `tb/v2/sa_tb_pkg.sv` (cấu hình, golden), `tb/v2/sa_sva.sv` (SVA, bind vào `sa_top`), `tb/v2/tb_sa_top.sv` (TB + 13 test, chọn bằng `+TEST=`), `tb/v2/run_regress.sh` (compile, chạy, URG).

## 1. Cấu trúc testbench

| Thành phần | Vai trò |
|---|---|
| `apb_master` | Thực hiện các giao dịch APB3: read, write, có wait state. Ghi lại PSLVERR |
| `a_driver`, `w_driver` | Đẩy stream A/W theo valid/ready, có khoảng trống ngẫu nhiên. Chọn bank |
| `c_sink` | Kéo `c_ready` ngẫu nhiên theo `+RDY` (%), có chế độ stall dài |
| `golden` | Hàm SV tính GEMM + bias + requant (INT8/BYPASS, ReLU), cho kết quả bit-exact |
| `scoreboard` | So từng hàng C với golden, đếm số hàng, đo latency |
| `perf_model` | Đếm CYC_BUSY, CYC_STALL, ROWS_A/C/W phía TB để so với PERF_* |
| SVA (`bind`) | Gồm giao thức, CDC, X, interlock. Xem mục 3 |
| covergroup | Functional coverage. Xem mục 4 |
| clock gen | Chu kỳ và pha của clk/PCLK ngẫu nhiên theo seed: tỉ lệ PCLK/clk từ 0.3 tới 5 |

## 2. Danh sách tính năng và cách kiểm

| ID | Tính năng (spec) | Yêu cầu cần chứng minh | Kiểm bằng | Test |
|---|---|---|---|---|
| F1 | GEMM datapath (§4, §5) | C = A·W bit-exact cho mọi giá trị INT8, mọi cột | scoreboard | t_rand_gemm, t_corner_values |
| F2 | Postproc INT8 (§6) | bias + M·s + làm tròn + `>>> S` + ZP + clamp đúng cho S = 0..31, ZP âm/dương | scoreboard | t_postproc_sweep |
| F3 | ReLU, BYPASS (§6) | ReLU kẹp tại ZP. BYPASS ra sat32 có/không ReLU | scoreboard | t_postproc_sweep |
| F4 | Stream A valid/ready (§3) | Hàng không bị mất hay lặp khi `a_ready = 0` | SVA A1, scoreboard | t_backpressure |
| F5 | Stream W + 2 bank (§5) | `w_ready = 0` khi bank đích đang dùng. Đổi bank khi đang có hàng trong mảng vẫn ra kết quả đúng | SVA W1–W2, scoreboard | t_bank |
| F6 | Stream C + stall ICG + skid (§3, §8) | `c_ready = 0` dài/ngắn không làm mất hay nhân đôi hàng. Dữ liệu giữ nguyên khi chưa được nhận | SVA C1–C2, scoreboard | t_backpressure |
| F7 | Latency (§3) | Không có stall thì hàng đầu ra sau đúng 21 chu kỳ | SVA L1 | t_smoke |
| F8 | Lỗi interlock (§5) | `err_not_loaded`, `err_partial` set đúng điều kiện, sticky, xóa được bằng W1C, `irq` theo IRQ_EN | SVA E1, kiểm qua APB | t_errors |
| F9 | CSR APB (§7) | Giá trị reset, RW readback, RO/WO/unmapped trả PSLVERR, wait state ở STATUS/PERF_CTRL | apb_master + kiểm, SVA P1–P3 | t_csr_access |
| F10 | Commit cấu hình (§7, Q4) | Cấu hình chỉ áp khi idle. Ghi shadow trong lúc pending thì PSLVERR. Hàng sau commit dùng cấu hình mới, hàng trước dùng cấu hình cũ | SVA G1, scoreboard theo cấu hình | t_cfg_commit_busy |
| F11 | Perf counters (§7) | PERF_* khớp với perf_model sau snapshot. Clear đưa về 0. Đọc trong lúc có traffic vẫn trả giá trị của lần snapshot gần nhất | so với perf_model | t_perf |
| F12 | CDC handshake (§7) | Bus cấu hình, `cmd_op`, `perf_snap` đứng yên trong suốt cửa sổ handshake. Đúng với mọi tỉ lệ clock | SVA X1–X3, clock ngẫu nhiên | mọi test, t_clk_ratio |
| F13 | Reset + reset chéo (§7, §8) | Reset giữa traffic qua `rst_n` riêng, `PRESETn` riêng, hoặc cả hai: **cả 2 domain** về giá trị reset, không treo handshake, chạy lại được ngay | SVA R1–R2, kiểm lại sau reset | t_reset_mid |
| F14 | Không có X (§8) | Datapath không reset nhưng `c_data` không có X khi `c_valid = 1`. Ngoại lệ duy nhất: hàng dùng bank chưa nạp (đã bị bắt bằng `err_not_loaded`), vì weight không reset. Các tín hiệu control, ready và irq không có X sau reset | SVA Z1–Z2 | mọi test |
| F15 | `test_mode` (§8) | `test_mode = 1` thì reset đi thẳng từ pin vào, bỏ qua bộ đồng bộ | test trực tiếp | t_test_mode |

## 3. Assertion (SVA)

| ID | Thuộc tính |
|---|---|
| A1 | `a_valid && !a_ready` thì chu kỳ sau `a_valid` vẫn là 1 và `a_data`, `a_bank` giữ nguyên (đây là giả định cho TB, kiểm phía driver) |
| W1 | `w_valid && !w_ready` thì chu kỳ sau `w_data`, `w_bank` giữ nguyên (giả định phía driver) |
| W2 | `w_ready` không lên 1 khi bank `w_bank` đang có hàng inflight |
| C1 | `c_valid && !c_ready` thì chu kỳ sau `c_valid` vẫn là 1 và `c_data` giữ nguyên |
| C2 | Số hàng ra không vượt quá số hàng vào (không có hàng ma) |
| OB_SK | Bộ đệm ra không bao giờ tràn: không có push khi skid đầy |
| RI_MAX, BK_MAX, BK_LD | Bất biến mà RTL dựa vào: `rows_inside ≤ 20`, `inflight ≤ 16`, đang nạp bank thì bank đó "chưa nạp" |
| L1 | Không có stall thì `c_valid` của hàng đầu xuất hiện sau đúng 21 chu kỳ kể từ lúc hàng A được nhận (L1_min: không sớm hơn) |
| E1 | Bit lỗi chỉ lên khi đúng điều kiện, giữ tới khi W1C |
| P1 | Giao thức APB: PSEL rồi mới tới PENABLE, PADDR/PWRITE/PWDATA giữ nguyên trong pha access |
| P2 | `PREADY = 0` thì các tín hiệu master giữ nguyên |
| P3 | PSLVERR chỉ có ý nghĩa khi `PREADY = 1` |
| G1 | Thanh ghi cấu hình active chỉ đổi khi `rows_inside == 0` |
| X1 | `cfg_pending` thì `cfg_shadow` không đổi. Phía clk: `cfg_new` thì bus vào core không đổi |
| X2 | `cmd_busy` thì `cmd_op` không đổi (từ chu kỳ thứ 2, vì `cmd_op` được ghi cùng cạnh với toggle). Phía clk: `cmd_new` thì `cmd_op` không đổi |
| X3 | Từ lúc toggle `cmd_ack_tgl` tới lúc `snap_done` (PCLK), `perf_snap` không đổi |
| R1 | Sau khi bất kỳ reset nào assert, cả `rst_core_n` lẫn `rst_apb_n` về 0 mà không cần clock |
| R2 | Trong reset, các toggle req/ack của cả 2 phía đều bằng 0 |
| Z1 | `c_valid` thì `!$isunknown(c_data)` (tắt khi `err_not_loaded` đang set, xem F14) |
| Z2 | Sau reset, `!$isunknown({a_ready, w_ready, c_valid, PREADY, PSLVERR, irq})` |

## 4. Functional coverage

| Covergroup | Bin |
|---|---|
| cg_values | A, W ∈ {−128, −1, 0, 1, 127, ngẫu nhiên}. Tổng tích chạm max/min của 19 bit |
| cg_postproc | S = 0..31 (đủ 32 bin). Dấu của ZP {âm, 0, dương}. M ∈ {0, 1, giữa, 0xFFFF}. Kết quả kẹp {lo, hi, trong khoảng}. relu × bypass (4 tổ hợp) |
| cg_bias | bias ∈ {INT32_MIN, âm, 0, dương, INT32_MAX}. Sat32 dương/âm ở BYPASS |
| cg_stream | Khoảng trống A/W {0, 1, 2–7, ≥ 8}. Độ dài stall C {1, 2, 3–7, ≥ 8}. Stall rơi vào hàng đầu/giữa/cuối tile |
| cg_bank | Bank 0/1 cho A và W. Đổi bank khi inflight. Ghi W vào bank bận (bị chặn) |
| cg_err | Mỗi loại lỗi × {set, W1C, irq bật/tắt} |
| cg_csr | Mỗi địa chỉ × {read, write} × {OK, PSLVERR}. Ghi cấu hình trong lúc pending |
| cg_commit | Commit khi {idle, busy}. Commit liên tiếp |
| cg_reset | Reset {rst_n, PRESETn, cả 2} × trạng thái {idle, streaming, đang handshake cfg, đang handshake cmd} |
| cg_clk | Tỉ lệ PCLK/clk {< 0.5, 0.5–1, 1–2, > 2} |

## 5. Danh sách test

| Test | Nội dung |
|---|---|
| t_smoke | Như smoke hiện có: nhiều tile, đo latency |
| t_rand_gemm | Ngẫu nhiên đầy đủ, nhiều seed |
| t_corner_values | A/W ở các giá trị cực trị, tổng tích ở max/min |
| t_postproc_sweep | Quét S = 0..31, ZP, M, ReLU, BYPASS, bias cực trị |
| t_backpressure | RDY 100/70/25/5, stall dài |
| t_bank | Đổi bank, ghi bank bận |
| t_errors | Gây từng loại lỗi, W1C, irq |
| t_csr_access | Quét toàn bộ bản đồ thanh ghi, các truy cập sai |
| t_cfg_commit_busy | Giữ core busy (c_ready = 0) trong lúc commit, ghi trong lúc pending và kiểm PSLVERR |
| t_perf | Snapshot và clear khi đang có traffic |
| t_reset_mid | 3 kiểu reset giữa chừng, rồi chạy lại một tile và kiểm |
| t_clk_ratio | Quét tỉ lệ clock |
| t_test_mode | Reset đi tắt khi `test_mode = 1` |

## 6. Điều kiện kết thúc (S3)

- 100% test PASS trên mọi seed của regression (mỗi test chạy ≥ 5 seed).
- 0 assertion fail.
- Code coverage (URG) ≥ 95% cho line, cond, toggle, FSM và branch. Phần loại trừ có ghi lý do, ví dụ nhánh `generate` của MAC_ARCH 1/2 (không được elaborate khi MAC_ARCH = 0), hay `ps_c_in` không dùng.
- Functional coverage 100%. Bin nào bỏ thì phải có lý do.
- Kết quả và số coverage ghi trong `docs/PNR_LOG_vi.md`. Lỗi tìm được khi kiểm ghi theo mẫu "hiện tượng / nguyên nhân / cách sửa / bằng chứng".

## 7. Cổng RTL freeze (trước PnR)

RTL chỉ được tag `rtl-freeze` khi qua đủ G1–G8. Sau tag, từ S4 trở đi không sửa RTL nữa. Nếu buộc phải sửa thì chạy lại toàn bộ G1–G8.

| # | Điều kiện | Tool | Ghi chú |
|---|---|---|---|
| G1 | Lint 0 error, 0 warning (warning còn lại phải có lý do) | xrun, VCS `+lint=all` | Đã bỏ `MAC_ARCH` 1/2 và cổng `ps_c_*` (bản thử giữ ở tag `s2-mac-trials`) |
| G2 | Regression S3 đóng theo mục 6 | VCS + URG | |
| G3 | X-prop: RTL không che X | VCS `-xprop` | |
| G4 | CDC/RDC cấu trúc sạch, mọi waiver có lý do | Spyglass CDC (Conformal CDC dự phòng) | |
| G5 | Sẵn sàng DFT: `check_dft_rules` 0 vi phạm. ICG do Genus chèn, chân TE nối `shift_enable`. Port scan do Genus thêm, RTL chỉ giữ `test_mode`. 9 chain (8 clk + 1 PCLK) | Genus | |
| G6 | Synth sạch: không latch, không flop bị xóa ngoài ý muốn, `check_design` sạch, 2.4 ns met | Genus | |
| G7 | LEC RTL so với netlist Genus: equivalent | Conformal LEC | |
| G8 | Review spec so với RTL: từng thanh ghi, bit, giá trị reset, port | thủ công, có checklist | Sai lệch thì sửa spec hoặc RTL, ghi lý do |

## 8. Ngoài phạm vi S3

- **GLS** (netlist + SDF, slow/fast): S10, dùng lại t_smoke và t_reset_mid.

## 9. Kết quả S3 (2026-12-23)

Xem `docs/PNR_LOG_vi.md`, mục "S3: kết quả cổng freeze". G1–G4 và G8 đạt. G5–G7 (Genus DFT, synth, LEC) còn lại trước khi tag `rtl-freeze`.
