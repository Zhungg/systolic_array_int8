# sa_top v2: systolic array INT8 8×8 (spec chờ duyệt)

Trạng thái: **đã duyệt ngày 2026-12-23**. Q1–Q6 đều chọn theo đề xuất. Các nhãn **[Duyệt Qx]** được giữ lại để truy vết. Cập nhật ở S3 (review G8) để khớp với RTL freeze.

Cơ sở so sánh: tag `v1-final`. v1 đạt 278 MHz ở MMMC multi, có PVS DRC 0 và LVS MATCH (xem `docs/PNR_LOG_vi.md`).

## 1. Chức năng

Mỗi lần đi qua mảng (K = 8), khối tính, cho từng cột c:

```
acc[m][c] = Σ_{k=0..7} A[m][k] × W[k][c]          A, W: int8 có dấu
s[m][c]   = acc[m][c] + bias[c]                     bias: int32 theo cột
INT8   : y = clamp( ((s × M[c] + rnd) >>> S[c]) + ZP , lo, 127 )
           lo = ZP nếu ReLU bật, ngược lại -128
BYPASS : y = sat32(s)   (nếu ReLU bật thì y = max(y, 0))
```

- M[c] là uint16 và S[c] thuộc 0..31, theo từng cột. `rnd = 1 << (S-1)` khi S > 0, nghĩa là làm tròn half-up. ZP là int8 dùng chung cho cả mảng.
- Ma trận có K > 8 thì host chạy nhiều lần ở chế độ BYPASS rồi tự cộng dồn kết quả INT32. v2 không có bộ đệm cộng dồn on-chip, vì gpdk045 không có SRAM.
- Mỗi chu kỳ vào 1 hàng A và ra 1 hàng C. Số hàng M không giới hạn. Throughput là 64 MAC/chu kỳ = 128 OPS/chu kỳ.

## 2. Những gì giữ lại và thay đổi so với v1

| Mục | v1 | v2 |
|---|---|---|
| Lưới, dataflow | 8×8 weight-stationary, weight double-buffer, bank bit đi cùng activation | giữ nguyên |
| Độ rộng partial sum trong mảng | 32 bit | **19 bit** (đủ chính xác, xem mục 4) **[Duyệt Q1]** |
| Bias | không có | int32 theo cột, **cộng ở khối hậu xử lý dưới đáy mảng** thay vì nạp vào hàng 0 **[Duyệt Q1]** |
| Hậu xử lý | không có | requant theo cột, ReLU, BYPASS INT32 |
| Giao tiếp dữ liệu | chỉ có valid | valid/ready cho A, W và C. Stall toàn mảng bằng ICG |
| Cấu hình | không có | APB3 slave, PCLK bất đồng bộ với clk, có CDC |
| Bảo vệ bank | chỉ có protocol | **chặn bằng phần cứng**: không cho nạp vào bank đang dùng **[Duyệt Q3]** |
| Reset | async, reset mọi flop (4774 flop) | async assert / sync deassert theo từng domain. Chỉ reset control, datapath không reset |
| Clock gating | không có | ICG khi stall, ICG cho thanh ghi weight theo bank, ICG theo valid trong từng PE |
| MAC | `MAC_PIPE=1` | `prod_q = a × w` rồi `ps + prod_q` (D3 = arch 0, xem mục 5). Tham số `MAC_ARCH` chỉ có trong bản synth thử (tag `s2-mac-trials`) |
| Bộ đếm hiệu năng | không có | busy, stall, số hàng vào/ra, số hàng W |

## 3. Sơ đồ khối và clock domain

```
             PCLK domain                    |            clk domain
                                            |
 APB ──> sa_csr_apb ── shadow cfg ──[cfg handshake: toggle req/ack, 2FF]──> cfg active (chốt khi core idle)
          │   ▲                             |                                 │
          │   └──[perf snapshot handshake]<─┼── sa_perf (đếm ở clk)           ▼
          └─> irq                           |  A ─>[in reg]─>[skew]─>[ sa_array 8×8 ]─>[deskew]─>[sa_postproc]─>[out buf 2]─> C
                                            |  W ─>[in reg]──────────────┘  ▲
 PRESETn ─>[rst sync PCLK]                  |  rst_n ─>[rst sync clk]       en_q (stall, registered) ─> ICG
                                            |  CTRL.enable ─>[2FF]─────────┘
```

Các module (RTL freeze):
- `sa_top`: chỉ nối dây, gồm cổng AND reset chéo và 2 `sa_rst_sync`.
- `sa_core`: toàn bộ domain clk, gồm cả các bộ đếm perf và phía clk của handshake (không tách `sa_perf` riêng).
- `sa_array` và `sa_pe`.
- `sa_postproc`.
- `sa_outbuf`.
- `sa_bank_ctl`: đếm số hàng đang chạy theo từng bank và theo dõi trạng thái nạp weight.
- `sa_csr_apb`: domain PCLK, gồm phía PCLK của handshake và `perf_q`.
- CDC và reset: `sa_sync2` (2FF) và `sa_rst_sync`. Handshake cho bus nằm ngay trong `sa_core`/`sa_csr_apb`, không có module `sa_cdc_bus` riêng.

## 4. Datapath

**Độ rộng.**
- Mỗi tích nằm trong khoảng [−16256, 16384]. Tổng 8 tích nằm trong [−130048, 131072].
- Giá trị lớn nhất 131072 = 2^17 cần 19 bit có dấu. Vì vậy `ACC_W = 19` là đủ chính xác, không bao giờ tràn.
- So với 32 bit, mỗi PE bớt 13 flop partial sum và bộ cộng ngắn đi 13 bit. Toàn mảng bớt khoảng 830 flop. Phần deskew cũng bớt theo.
- **[Duyệt Q1]** Nếu bias được nạp vào hàng 0 như kế hoạch cũ, partial sum phải giữ đủ 32 bit qua cả 8 hàng. Spec chọn cộng bias ở đáy mảng: chỉ cần 8 bộ cộng 32 bit thay vì 64.
- Điểm phụ: cách này cũng xóa được cảnh báo LVS `Different labels for net` (L-11), vì không còn bit dấu bị lặp ra port.

**PE.**
- Giữ nguyên double-buffer: `w_bank0/1`, bank bit đi cùng activation, nạp weight theo kiểu shift xuống dọc cột.
- Thêm bit `v` đi cùng activation, giống bank bit. Thanh ghi `prod`/`ps` chỉ có enable khi `v = 1`, nên Genus sinh được ICG. Khi không có dữ liệu thì không có toggle, và cũng không cần ép activation về 0 như v1.
- Flop datapath không reset. Ở đầu ra, chỉ hàng có `v = 1` mới được dùng.

**Hậu xử lý (`sa_postproc`, 8 làn).**
- P1: `s = sext(acc) + bias` (33 bit).
- P2–P3: `s × M`, 33×16 bit, chia 2 tầng.
- P4: làm tròn, dịch, cộng ZP, clamp/ReLU, chọn mux INT8 hay BYPASS.
- **[Duyệt Q2]** Mỗi làn ra vẫn rộng 32 bit (`c_data[c*32 +: 32]`). Ở chế độ INT8, làn ra là giá trị int8 đã sign-extend. Giữ 256 pin như v1 để tiện so sánh. Phương án khác là gói INT8 vào 64 bit: ít pin và ít toggle hơn, nhưng port thay đổi theo chế độ.

**Latency.** Từ lúc hàng A được nhận đến lúc `c_valid` của hàng đó lên, TB smoke đo được **21 chu kỳ** với N = 8, giống nhau ở cả 3 `MAC_ARCH`. Con số này gồm:
- 1 chu kỳ thanh ghi input.
- N−1 + N−1 chu kỳ để hàng đi tới PE(7,7). Cột cuối không qua deskew.
- 2 chu kỳ trong PE (prod, ps).
- 3 chu kỳ postproc.
- 1 chu kỳ outbuf.

Latency không ảnh hưởng throughput.

## 5. Kiến trúc MAC để synth thử (D3)

| `MAC_ARCH` | Mô tả | Đường găng dự kiến | Chi phí |
|---|---|---|---|
| 0 | `prod_q = a × w`, sau đó `ps + prod_q` (giống v1 `MAC_PIPE=1`, nhưng cộng 19 bit) | tầng nhân 8×8 | thấp nhất |
| 1 | Nhân tách 2 tích riêng (nibble thấp của w không dấu, nibble cao có dấu), thanh ghi giữ 2 tích, tầng sau cộng 3 input | cân bằng giữa 2 tầng | thêm flop tích |
| 2 | Như 1, nhưng partial sum đi dọc cột ở dạng carry-save (sum, carry), mỗi PE là 2 hàng nén 3:2, không có CPA. CPA 19 bit đặt một lần ở đáy mỗi cột | ngắn nhất trong PE | gấp đôi flop partial sum |

Cả 3 kiến trúc cho kết quả bit-exact như nhau trên cùng TB smoke. **Kết quả S2: chọn arch 0** (D3, `docs/PNR_LOG_vi.md`). RTL freeze chỉ giữ arch 0. Arch 1/2 nằm ở tag `s2-mac-trials`.

## 6. Giao tiếp (domain clk)

| Port | Hướng | Bit | Mô tả |
|---|---|---|---|
| `clk`, `rst_n` | in | 1 | clock lõi, reset active-low (async assert, sync deassert bên trong) |
| `a_valid`, `a_ready` | in / out | 1 | handshake cho hàng A. `a_ready` lấy trực tiếp từ flop |
| `a_data` | in | 64 | `a_data[k*8 +: 8] = A[m][k]` |
| `a_bank` | in | 1 | bank weight mà hàng này dùng |
| `w_valid`, `w_ready` | in / out | 1 | handshake cho hàng W, gửi hàng đáy trước, 8 hàng cho một bank |
| `w_data` | in | 64 | `w_data[c*8 +: 8] = W[r][c]` |
| `w_bank` | in | 1 | bank đang nạp |
| `c_valid`, `c_ready` | out / in | 1 | handshake cho hàng C |
| `c_data` | out | 256 | xem Q2 |
| `test_mode` | in | 1 | DFT: bỏ qua bộ đồng bộ reset. `scan_en`, scan in/out do Genus thêm ở S4 (G5) |

**Quy tắc handshake.** Một beat được truyền khi `valid && ready`. Khi `valid = 1` thì bên gửi giữ nguyên dữ liệu cho đến lúc được nhận (SVA kiểm điều này).

**Stall.**
- `en_q` là một flop. Toàn bộ domain dữ liệu (in reg, skew, mảng, deskew, postproc) chỉ chạy khi `en_q = 1`. Genus sẽ tạo clock gating theo enable này (một tầng ICG gần root). `a_ready` và `w_ready` cũng bằng `en_q`.
- Đầu ra có bộ đệm `sa_outbuf` 2 entry. `en_q` được tính lại mỗi chu kỳ là "sau chu kỳ này bộ đệm còn ≤ 1 entry". Hệ quả: không bao giờ có push khi skid đầy, và RTL dựa vào bất biến này (SVA OB_SK).
- Vì `en_q` chậm 1 chu kỳ, sau khi `c_ready` hạ xuống có thể còn đúng 1 hàng đi ra, và entry thứ 2 hứng hàng đó. Không mất dữ liệu.
- Khi `c_ready` luôn bằng 1 thì đạt throughput 1 hàng/chu kỳ.
- `c_ready` chỉ đi vào logic tính `en_q` và bộ đệm, không đi thẳng tới ICG.

**Chặn bank [Duyệt Q3].**
- `sa_bank_ctl` đếm số hàng A của từng bank đang nằm trong mảng: tăng khi nhận hàng, giảm khi bank bit của hàng đó ra khỏi cột cuối.
- `w_ready = en_q && !busy[w_bank]`. `busy` là flop, còn `w_bank` là port, nên có một đường port-to-port rất ngắn, sẽ được constraint riêng.
- Các lỗi được bắt và giữ lại (sticky), báo qua `STATUS` và `irq`:
  - Hàng A dùng một bank chưa nạp đủ 8 hàng.
  - Đổi bank khi đang nạp dở.

## 7. CSR APB (domain PCLK)

APB3, slave 32 bit, `PADDR[11:0]`, có `PREADY` và `PSLVERR`.

| Offset | Tên | Truy cập | Nội dung |
|---|---|---|---|
| 0x000 | `ID` | RO | `0x5A08_0200` (mảng 8×8, v2.0) |
| 0x004 | `CTRL` | RW | [0] `enable`. Ghi được bất cứ lúc nào, kể cả khi đang pending |
| 0x018 | `MODE` | RW | [0] `relu`, [1] `bypass`. Thuộc bus cấu hình, có hiệu lực sau commit |
| 0x008 | `STATUS` | RO / W1C | [0] busy, [1] cfg_pending, [8] err_bank_not_loaded, [9] err_partial_load (bit 8–9 là W1C) |
| 0x00C | `IRQ_EN` | RW | mask cho các bit lỗi |
| 0x010 | `CFG_COMMIT` | WO | ghi 1 để chuyển shadow sang active |
| 0x014 | `OUT_ZP` | RW | [7:0] ZP int8 |
| 0x020–0x03C | `BIAS[0..7]` | RW | int32 |
| 0x040–0x05C | `SCALE[0..7]` | RW | [15:0] M, [20:16] S |
| 0x060 | `PERF_CTRL` | WO | [0] clear, [1] snapshot |
| 0x064–0x074 | `PERF_*` | RO | CYC_BUSY, CYC_STALL, ROWS_A, ROWS_C, ROWS_W (đọc từ bản snapshot) |

**Quy tắc.**
- Địa chỉ không tồn tại, ghi vào RO, hay đọc WO đều trả `PSLVERR = 1`.
- Ghi vào `BIAS`, `SCALE`, `OUT_ZP`, `MODE`, `CFG_COMMIT` trong lúc `cfg_pending = 1` cũng trả `PSLVERR`. Như vậy bus shadow đứng yên trong suốt thời gian chuyển sang domain clk.
- `enable` nằm riêng trong `CTRL`. Nếu để chung với cấu hình thì có thể deadlock: commit chờ core idle, nhưng khi `enable = 0` mà mảng còn dữ liệu thì core không bao giờ idle.
- Ghi W1C vào `STATUS` và ghi `PERF_CTRL` đều đi qua một handshake lệnh sang domain clk, và `PREADY` chờ cho đến khi có ack.
- Hàng A nào được nhận từ chu kỳ commit có hiệu lực trở đi thì dùng cấu hình mới.
- Ghi `PERF_CTRL.snapshot` thì `PREADY` giữ ở 0 cho đến khi snapshot quay về qua handshake. Thời gian chờ có giới hạn, khoảng 2 chu kỳ đồng bộ mỗi chiều. Đây là chỗ dùng wait state của APB.

**CDC (PCLK bất đồng bộ với clk).**

| Tín hiệu | Hướng | Cách đồng bộ |
|---|---|---|
| bus cấu hình (khoảng 440 bit) | PCLK sang clk | bus đứng yên trong lúc truyền. Toggle req qua 2FF. Core chỉ chốt khi **idle** (không còn hàng trong mảng), sau đó toggle ack về qua 2FF |
| `CTRL.enable` | PCLK sang clk | level, 2FF |
| perf snapshot | clk sang PCLK | req/ack. Core chụp các bộ đếm vào `perf_snap` và toggle ack trên cùng một cạnh clk. Ở chu kỳ handshake hoàn tất (ack đã qua 2FF), PCLK chép `perf_snap` vào thanh ghi `perf_q` của domain PCLK. `PRDATA` chỉ đọc `perf_q`, nên không có logic tổ hợp trên đường crossing |
| `busy`, các bit lỗi | clk sang PCLK | level / sticky qua 2FF, nguồn đều là flop (`busy` được register trong clk trước khi qua, L-20). Xóa W1C qua handshake lệnh: core chốt `cmd_op` vào `cmd_q` khi có request đã đồng bộ, thực hiện ở chu kỳ sau (`cmd_go`) rồi toggle ack. Ngay sau W1C, bit lỗi có thể còn hiện thêm 1 lần đọc (2 bộ đồng bộ độc lập) |
| reset | – | mỗi domain có một `sa_rst_sync` riêng (async assert, sync deassert, 2 tầng). Bỏ qua bằng `test_mode`. **Reset chéo:** cả hai bộ đồng bộ đều nhận `rst_n & PRESETn`, nên reset bất kỳ phía nào cũng reset cả hai domain. Nhờ vậy không có RDC trên các toggle handshake, và không còn yêu cầu hệ thống phải assert hai reset cùng lúc |

**SDC.**
- clk và PCLK không được set false path. Mọi đường crossing bị chặn bằng `set_max_delay -datapath_only` bằng **1 chu kỳ của domain đích** (clk tới PCLK: chu kỳ PCLK; PCLK tới clk: chu kỳ clk). Bản Genus không dùng `-datapath_only` (L-15). Lần đầu đặt bằng chu kỳ nhỏ hơn trong hai clock là quá chặt (L-17).
- Flop đồng bộ có `dont_touch` và nên đặt gần nhau.

**Kiểm CDC cấu trúc.** Dùng Conformal Constraint Designer (`ccd/run_ccd.sh`). SpyGlass không có license `Advanced_CDC`, chỉ dùng cho lint. Mọi crossing đều Pass, waiver có lý do trong `ccd/CDC_REVIEW.md`.

## 8. Reset, clock gating, DFT

- **Flop được reset:** valid, bank bit, `en_q`, các bộ đếm, FSM, CSR và bộ đồng bộ.
- **Flop không reset:** activation, weight, partial sum, prod, dữ liệu postproc và dữ liệu outbuf.
  - TB phải chứng minh output không có X khi `c_valid = 1` sau reset.
  - GLS cũng phải không có X.
- **ICG** do Genus chèn từ các enable trong RTL (RTL không instance ICG), dùng cell gsclib045 `TLATNTSCA*`, có chân SE/TE.
  - Có 3 loại: stall (`en_q`), weight bank (`w_load` của từng bank) và valid trong PE.
  - Chân TE nối `shift_enable`, nên khi `scan_en = 1` thì ICG mở clock.
- **DFT:**
  - Có 2 domain scan clock là clk và PCLK, chain riêng cho từng domain: 8 chain clk + 1 chain PCLK (chốt 2026-12-23), không có chain đi qua 2 domain.
  - `test_mode` cho phép reset đi thẳng từ pin vào, bỏ qua bộ đồng bộ.
  - Mục tiêu stuck-at ≥ 99% (v1 đạt 99.84%) và có số đo transition fault.

## 9. Mục tiêu PPA (là mục tiêu, chưa phải số đo)

- **Signoff:** SS 0.9 V / 125 C, cùng MMMC multi như v1 (4 RC corner, OCV ±5%, CPPR).
- **Fmax:** tối thiểu phải vượt 278 MHz của v1. Mục tiêu là 333 MHz (3.0 ns).
- **Điểm vận hành:** chọn theo GOPS/W (D4). Vẫn báo Fmax, area và power ở từng điểm.
- **Tùy chọn, quyết định ở S11:** gsclib045 có thêm lib 1.08 V (slow) và 1.32 V (fast), có thể so sánh điện áp. Ngoài ra có lib multibit DFF (DFF2/DFF4) để giảm power của flop.
- **Effort:** Genus `high`, Innovus `design_flow_effort extreme` (D11).

## 10. Verification (S3, tóm tắt)

- **Testbench:**
  - TB SystemVerilog chạy trên VCS, có `-cm line+cond+tgl+fsm+branch` và URG.
  - Có agent cho APB, cho A/W stream và cho C sink. Phía C sink chèn `c_ready = 0` ngẫu nhiên.
  - Golden model là hàm SV tính GEMM + requant.
  - Scoreboard so sánh bit-exact.
  - Hai clock có chu kỳ và pha ngẫu nhiên theo từng seed.
- **SVA:**
  - Handshake: dữ liệu giữ nguyên khi chưa được nhận.
  - Giao thức APB.
  - Bus CDC đứng yên khi req chưa có ack.
  - Không có X khi valid.
  - Chặn bank hoạt động đúng.
  - Latency đúng LAT.
- **Functional coverage:** chế độ INT8/BYPASS × ReLU, saturate dương/âm, mọi giá trị S, đổi bank, stall dài/ngắn, commit lúc đang busy, mọi thanh ghi CSR, mọi loại lỗi, reset giữa chừng.
- **Đạt khi:** 100% test pass, code coverage ≥ 95% (phần loại trừ có lý do), functional coverage 100%.
- **GLS:** chạy Xcelium với SDF. Tắt timing check ở flop đồng bộ đầu tiên, có ghi lý do.

## 11. Tổ chức repo

- v2 làm trên nhánh `v2`. v1 được giữ ở tag `v1-final`.
- RTL v2 thay thế `rtl/` với các file mới liệt kê ở mục 3. TB nằm ở `tb/v2/`. Flow scripts được cập nhật để nhận 2 clock.

## Các điểm cần duyệt

- **Q1.** Partial sum 19 bit, bias cộng ở đáy mảng (không nạp vào hàng 0).
- **Q2.** Làn ra 32 bit, INT8 sign-extend, giữ 256 pin (phương án khác: gói INT8 vào 64 bit).
- **Q3.** Chặn bank bằng phần cứng (`w_ready` hạ khi bank bận) cộng thêm cờ lỗi (phương án khác: chỉ báo lỗi).
- **Q4.** Commit cấu hình chỉ có hiệu lực khi core idle. Ghi vào shadow trong lúc đang pending thì trả `PSLVERR`.
- **Q5.** Requant dùng M uint16 và S 5 bit theo cột, ZP chung (phương án khác: M int32 như TFLite, tốn area gấp khoảng 2).
- **Q6.** K > 8 do host tự cộng dồn ở chế độ BYPASS, không có bộ đệm cộng dồn on-chip.
