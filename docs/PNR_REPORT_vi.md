# Báo cáo kỹ thuật: systolic array INT8 8×8 v2 trên gpdk045, RTL đến GDSII

Ngày chốt: 2026-12-26. Nhánh `v2`, commit `7cc7c84` (flow) và `84775fd` (`docs/tools`).

Mọi con số trong báo cáo này đều được chép từ `docs/PNR_LOG_vi.md` hoặc `runs/summary.csv`. Hai file đó ghi đường dẫn tới log và report gốc của từng lần chạy. Lệnh chạy của từng tool nằm trong `docs/tools/<tool>.md`.

## 1. Thiết kế

- **Chức năng:** mảng 8×8 kiểu weight-stationary với weight double-buffer. Mỗi chu kỳ nhận 1 hàng A và trả 1 hàng C, tương đương 64 MAC hay 128 OPS mỗi chu kỳ. Đặc tả chi tiết nằm ở `docs/SPEC_v2.md`.
- **Hậu xử lý theo cột:** cộng bias int32, requant (M uint16, S 0..31, làm tròn half-up, ZP), ReLU, và chế độ BYPASS INT32.
- **Giao tiếp:**
  - valid/ready cho A, W và C. Khi stall, toàn mảng bị dừng bằng ICG.
  - CSR qua APB3, chạy trên PCLK bất đồng bộ với clk. Cấu hình đi qua handshake toggle req/ack với bộ đồng bộ 2FF.
- **Reset:** async assert / sync deassert, riêng cho từng domain. Chỉ phần điều khiển được reset.
- **DFT:** muxed scan, 9 chain, 8756 flop. 171 ICG có TE nối `scan_en`.
- **Công nghệ:** gpdk045 (`gsclib045` SVT + LVT + HVT), 11 lớp metal, slow 0.9 V / fast, 125 °C.

## 2. Kết quả chốt (run `p3p4_u60_mvt`)

| Hạng mục | Kết quả |
|---|---|
| Clock | **3.4 ns (294 MHz)**, PCLK 10 ns |
| Thông lượng đỉnh | 37.65 GOPS (128 OPS × 294 MHz) |
| Die / core | 602.60 × 602.11 µm / 590.60 × 589.95 µm, util 0.60 |
| Std cell | 58308 cell, 162136.728 µm² |
| Multi-Vt (SVT / LVT / HVT) | 23294 / 27256 / 7758 |
| Decap / filler | 198925 DECAP2 (cũng dùng để đạt mật độ Oxide) / 71484 filler |
| Setup, Tempus SI trên SPEF Quantus signoff | **WNS +0.010 ns, TNS 0** (`FUNC_SETUP_VIEW`) |
| Hold, Tempus SI, 6 view | ≥ +0.009 ns (SCAN), FUNC +0.014 ns |
| Recovery / removal | +1.675 / +0.033 ns |
| DRV, glitch, `all_violators` | 0 / 0 / trống |
| Innovus DRC / antenna / connectivity | 0 / 0 / 0 |
| PVS LVS | **MATCH** |
| PVS DRC sau metal fill | 1 điểm via stack (L-51, được chấp nhận) |
| PVS antenna (`DIODE=cont`) | 12 điểm (L-51, được chấp nhận). Deck PDK báo 98 lỗi, được waive theo W-ANT-1 (L-41) |
| GLS có SDF signoff | slow **14/14 PASS**, fast **14/14 PASS** |
| LEC netlist Innovus so với Genus | **9050/9050 Equivalent**, PASS |
| ATPG (Modus) | stuck-at TCov 99.86 % / ATCov 99.97 %; transition TCov 96.63 % / ATCov 96.74 % |
| Công suất (Voltus, activity 0.2) | 12.068 mW: internal 7.014, switching 5.043, leakage 0.011 mW |
| Công suất theo vector GLS | 12.977 mW trong cửa sổ có công suất cao nhất. Đỉnh profile 13.61 mW |
| IR drop xấu nhất | 6.041 mV (0.67 % VDD), theo vector |
| EM | Lưới nguồn: J/Jmax tối đa 0.366, 0 vi phạm. Signal EM: 0 vi phạm |

## 3. Flow và tool

| Bước | Tool | Script |
|---|---|---|
| Lint, regression, coverage | Xcelium 23.09, VCS + URG, SpyGlass | `tb/v2/run_lint.sh`, `run_regress.sh` |
| CDC / RDC | Conformal CCD, SpyGlass CDC | `docs/tools/conformal_ccd.md`, `spyglass.md` |
| Synthesis + DFT | Genus 23.1 (PLE rcworst) | `synthesis/v2/run_syn_dft.sh` |
| ATPG + pattern sim | Modus 20.1, Xcelium | `synthesis/v2/atpg_v2.tcl`, `run_pattern_sim.sh` |
| P&R | Innovus 23.11 Stylus | `physical_design/v2/run_pnr_v2.sh 01 … 07s` |
| Extraction signoff | Quantus (effort signoff, 4 RC corner) | stage `08q` |
| STA signoff | Tempus 23.10 SI | stage `08t` |
| Signal EM | Innovus `check_ac_limits` | stage `08e` |
| IR / EM / power | Voltus 23.10 | stage `09p`, `09s`, `09d`, `09v` |
| DRC / LVS / antenna / fill | PVS | `docs/tools/pvs.md` |
| GLS có SDF | Xcelium 23.09 | `tb/v2/run_gls.sh` |
| LEC | Conformal LEC 23.20 | `equivalence_checking/v2/run_lec_pnr.sh` |

MMMC có 4 RC corner: `RC_WORST_125`, `RC_BEST_0`, `RC_WORST_0` và `RC_BEST_125`, dùng qrcTechFile rcworst/rcbest. Có 8 analysis view. Setup có 2 view, FUNC và SCAN trên SS + rcworst. Hold có 6 view, FUNC và SCAN trên FF + rcbest, FF + rcworst và SS + rcbest. Timing dùng OCV + CPPR từ bước place, derate ±5 %.

## 4. Quá trình chọn chu kỳ

### 4.1 Cơ sở v1 (`runs/summary.csv`, TQuantus của Innovus, MMMC multi)

| Chu kỳ (ns) | 5.0 | 4.8 | 4.6 | 4.4 | 4.2 | 4.0 | 3.8 | **3.6** |
|---|---|---|---|---|---|---|---|---|
| Setup WNS (ns) | +0.050 | +0.051 | +0.056 | +0.036 | +0.021 | +0.027 | +0.047 | **+0.026** |
| Hold WNS (ns) | +0.009 | +0.005 | +0.008 | +0.008 | +0.002 | +0.003 | +0.007 | +0.010 |
| Std cell area (µm²) | 75291.6 | 76029.3 | 75452.0 | 75919.6 | 78012.6 | 78608.7 | 79600.8 | 81862.1 |
| Power (mW) | 6.924 | 7.272 | 6.942 | 7.306 | 8.529 | 8.309 | 8.726 | 9.562 |

v1 đạt 3.6 ns (278 MHz) và sạch PVS DRC/LVS. Spec v2 đặt yêu cầu phải vượt 278 MHz, với mục tiêu 333 MHz (3.0 ns).

Cũng ở 200 MHz, khi đổi từ 1 RC corner sang MMMC 4 corner kèm derate, setup WNS giảm từ +0.493 xuống +0.050 ns. Vì vậy Fmax chỉ được đo với MMMC đa corner.

### 4.2 v2: quét chu kỳ ở Genus có PLE (L-26)

| Chu kỳ (ns) | 2.8 | 3.0 | 3.2 | **3.4** | 3.6 |
|---|---|---|---|---|---|
| WNS clk (ps) | −420.5 | −231.3 | −47.2 | **0** | 0 |
| Diện tích cell (µm²) | 274787 | 277722 | 248547 | **209036** | 204794 |
| Công suất (mW) | 20.73 | 19.60 | 16.09 | **12.85** | 11.18 |

Không có PLE, Genus đạt 2.4 ns với 170121 µm². Khi bật PLE, cùng RTL đó trượt −873 ps, vì tải của dây trên net fanout-1 tăng từ khoảng 0.4 fF lên khoảng 3.7 fF. Mục tiêu 3.0 ns đòi phải thêm pipeline cho bộ nhân trong PE và postproc, tức là mở lại RTL freeze. Chu kỳ được chốt là 3.4 ns.

### 4.3 MAC (S2) và CTS (S5)

- **MAC:** cả 3 kiến trúc đều đạt 2.4 ns khi chưa tính dây. Arch0 nhỏ hơn arch2 6.1 % diện tích và ít hơn arch1 4.6 % công suất, nên được chọn (D3).
- **CTS** trên run `p3p4_u60_mvt_l36`:

  | Cấu hình | Skew clk | Insertion | Buffer + ICG | Clock power |
  |---|---|---|---|---|
  | **A: CCOpt, useful skew extreme, NDR 2W2S** | 0.160 ns | 0.42–0.58 ns | 56 + 169 | 0.743 mW |
  | B: flexible H-tree 4×4 | 0.228 ns | 0.46–0.69 ns | 73 + 198 | 0.899 mW |

  Cấu hình A được chọn. Ở bản cuối, clock được hạ xuống M3–M5 với `min_cut 2` để sạch lỗi via stack của PVS (L-38). Skew clk ở bản cuối là 0.169 ns.

## 5. Timing closure ở signoff

| Mốc | Engine | Setup WNS / TNS | Hold WNS |
|---|---|---|---|
| Sau route, `chain_l45` | Innovus TQuantus medium | +0.014 ns / 0 | +0.007 ns |
| Cùng DB, RC signoff | Innovus Quantus signoff | −0.063 ns / −0.506 ns | +0.008 ns |
| Cùng DB, STA signoff | Tempus SI | −0.058 ns / −0.660 ns (32 endpoint) | +0.006 ns |
| Opt trên RC signoff (06s, L-48) | Innovus Quantus signoff | +0.031 ns / 0 | +0.013 ns |
| **Bản cuối `chain_s6d`** | **Tempus SI** | **+0.010 ns / 0** | **+0.009 ns** |

Path xấu nhất trước khi sửa đi từ `u_core/cfg_reg[299]` (fanout 97, qua `BUFX2LVT` fanout 50 và `INVX3LVT` fanout 51) vào cây cộng `g_pp` của postproc. RC signoff chậm hơn TQuantus khoảng 60–70 ps. Stage 06s chạy `opt_design -post_route` trực tiếp trên RC của Quantus signoff, với target setup và hold đều là 30 ps.

## 6. Power integrity (Voltus, `FUNC_SETUP_VIEW`, SPEF signoff)

| Phân tích | Công suất | IR VDD | IR VSS | Ghi chú |
|---|---|---|---|---|
| Static (activity 0.2) | 12.068 mW | 1.54 mV | 1.652 mV | J/Jmax 0.341 / 0.366, Reff 2.64–16.62 Ω |
| Dynamic vectorless | 11.907 mW | 5.71 mV | 5.505 mV | decap đặt sẵn 0.126 nF |
| Vector profile (VCD 4608.7 ns từ GLS có SDF) | idle khoảng 0.53 mW, đỉnh 13.61 mW | — | — | chọn cửa sổ đỉnh 2949.568–2966.568 ns |
| Vector-based (5 chu kỳ, 20 ps) | 12.977 mW | 5.76 mV | 6.041 mV | 0 vi phạm |

Lưới nguồn gồm ring M11/M10 và stripe M10/M11 (30 cặp mỗi lớp, rộng 1.0 µm, pitch 20 µm) cộng follow-pin M1. IR xấu nhất dưới 1 % VDD, còn rất xa ngưỡng 5 % (45 mV).

Ảnh (`docs/img/`):
- `sa_final_layout.png`: layout cuối từ `sa_07_final.enc`, chụp bằng `gui_dump_picture` trong Innovus chạy dưới `xvfb-run`.
- `sa_final_clock.png`: chỉ hiện 231 net clock (`get_db nets -if {.is_clock==true}`), tô vàng.
- `sa_final_ir_vdd.png`, `sa_final_ir_vss.png`: plot `ir_linear` do Voltus tự ghi ở `voltus/vector_rail/ALL_125C_dynamic_2/Reports/{VDD,VSS}/ir_linear.gif` (rail theo vector), đổi sang PNG.

## 7. Nhật ký lỗi

`docs/PNR_LOG_vi.md` có 55 mục (L-01 đến L-55), mỗi mục ghi hiện tượng, nguyên nhân, cách sửa và bằng chứng. Các mục đáng chú ý nhất:

| Mục | Vấn đề | Cách sửa |
|---|---|---|
| L-26 | Genus đạt 2.4 ns khi không tính dây, nhưng trượt −873 ps khi bật PLE | Quét chu kỳ có PLE, chốt 3.4 ns |
| L-29 | Innovus 23.1 bỏ qua `set_max_delay -datapath_only`, nên ràng buộc CDC bị mất mà flow vẫn chạy | Sinh SDC riêng cho Innovus. Runner cho stage fail khi log có `**ERROR` |
| L-36 | 3 thư viện Vt dùng chung tên `slow_vdd1v0`, nên `set_driving_cell` bị bỏ | Đổi tên thư viện trong bản copy liberty LVT/HVT |
| L-38 | PVS báo stack via thiếu 2 cut thẳng hàng, trong khi Innovus không biết rule này | Hạ clock xuống M3–M5, đặt NDR `min_cut 2`, thêm stage ECO 06v |
| L-41 | PVS antenna báo lỗi mà Innovus báo 0, vì deck coi chân CK là diode | Dùng chế độ `DIODE=cont`, thêm buffer `ANTBUF`, waiver W-ANT-1 |
| L-43 | GDS multi-Vt ghi các cell LVT/HVT thành vỏ trỏ tới cell SVT, mất lớp Vt | Sửa FOREIGN trong LEF LVT/HVT, stream lại ở 07s |
| L-45 | Mật độ Oxide chỉ 19.3 % | Dùng DECAP2 làm fill Oxide |
| L-48 | Setup âm trên RC signoff | Stage 06s: opt trên Quantus signoff |
| L-52 / L-53 | GLS có SDF: `altos_latch` không resolve, X từ flop đầu của bộ đồng bộ | Nạp model cell như source thường; tắt tcheck trên flop đầu bằng `-tfile` |
| L-54 | Voltus: 5 lỗi khi chạy rail lần đầu, trong đó lỗi parse ICT không dừng flow | Dùng ICT chỉ chứa EM; thêm cổng runner cho `^Error (in|while) ` |
| L-55 | Conformal không đọc được `test_cell (LVT)` trong liberty | Ghi bản copy liberty có `test_cell ()` |

## 8. Hạn chế còn lại (được người dùng chấp nhận ngày 2026-12-25)

- Margin hold chỉ +13 ps theo Innovus (+9 ps theo Tempus), chưa đạt mục tiêu 30 ps. Margin setup theo Tempus chỉ +10 ps.
- 13 điểm chỉ deck PVS báo (12 antenna `DIODE=cont`, 1 via stack, L-51). Ở Innovus, các điểm này được ghi nhận là sạch. Nếu sửa thì chạy 06v → 07 → PVS → 08q → 08t, không chạy 06s.
- Chưa dùng được PBA: Tempus báo `No constrained timing paths with given description found`, nên số signoff đang theo GBA.
- PGV của stdcell chỉ có view Early. Nguồn áp cho phân tích IR là giả định (4 điểm mỗi net trên core ring), vì block không có pad.
- EM lưới nguồn chỉ tính avg.
- Hiệu suất 1.95 TOPS/W (28.46 GOPS) được đo ở Genus với TCF, trước PnR. Chưa đo lại sau route.

## 9. Hướng phát triển

- Thêm 1 tầng pipeline cho bộ nhân PE và bộ nhân P2 33×9 của postproc để nhắm 3.0 ns. Việc này phải mở RTL freeze và chạy lại G1–G8.
- Retime hoặc nhân bản `cfg_reg` (fanout 97) để bớt tầng buffer trên đường găng.
- Chạy `opt_signoff` của Tempus ECO để tăng margin hold lên 30 ps.
- Đóng 13 điểm PVS theo quy trình ở mục 8.

## 10. Bullet CV

- Thực hiện trọn flow RTL-to-GDSII cho systolic array INT8 8×8 (APB3 CSR, CDC, ICG, requant theo cột) trên gpdk045 bằng bộ tool Cadence (Genus, Innovus, Quantus, Tempus, Voltus, PVS, Conformal, Modus, Xcelium). Đóng timing signoff ở **294 MHz**: Tempus SI có WNS +10 ps và TNS 0 trên 8 view MMMC, với 4 RC corner, OCV và CPPR.
- Đạt signoff vật lý với **LVS MATCH**, Innovus DRC và antenna bằng 0, và **9050/9050 điểm equivalent** khi chạy LEC netlist sau route so với Genus. GLS có SDF signoff **pass 14/14 test** ở cả corner slow và fast.
- Phân tích power integrity bằng Voltus (static, vectorless và vector-based từ VCD của GLS có SDF): **12.98 mW**, IR drop xấu nhất **6.04 mV (0.67 % VDD)**, 0 vi phạm EM. Dùng multi-Vt (SVT/LVT/HVT) với 58k cell trên 0.16 mm².
- Phát hiện và sửa setup âm −58 ps chỉ lộ ra trên RC signoff, bằng cách opt post-route trực tiếp trên SPEF Quantus. Ghi lại 55 lỗi của flow, mỗi lỗi kèm nguyên nhân, cách sửa và bằng chứng, trong đó có các khác biệt giữa luật của Innovus và deck PVS (stack via, antenna diode, lớp Vt trong GDS).
- DFT: 9 scan chain, 8756 flop, ATPG Modus đạt stuck-at **99.97 % ATCov** và transition 96.74 % ATCov; mô phỏng pattern 0 miscompare.
