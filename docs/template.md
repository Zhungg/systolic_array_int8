# Mẫu ghi chép cho dự án sa_int8_45nm

File này có 2 mẫu:

- **Phần A.** Mẫu file ghi cho từng tool: `docs/tools/<tool>.md`. Mỗi tool có một file, ghi đã làm gì và các lệnh nguyên văn của từng bước con.
- **Phần B.** Mẫu một mục lỗi `L-xx` trong `docs/PNR_LOG_vi.md`. Chỉ ghi mục này sau khi lỗi đã được sửa.

Quy tắc chung:

1. **Chép nguyên văn.** Lệnh, option và thông báo lỗi chép đúng từ script hoặc log. Không diễn giải lại.
2. **Không bịa số.** Mọi con số phải có nguồn là một file report hoặc log. Ghi kèm đường dẫn file đó.
3. **Ghi ngay khi làm.** File tool được cập nhật trong cùng bước với lần chạy, trước khi báo cáo kết quả.
4. **Đánh dấu điều chưa chắc.** Điều chưa kiểm chứng ghi rõ là *giả thuyết, chưa kiểm chứng*.
5. **Đường dẫn tương đối.** Đường dẫn tính từ gốc repo (`~/projects/systolic_array_int8`). Đường dẫn ngoài repo (PDK, `/opt/eda`, overlay) thì ghi tuyệt đối.

---

## Phần A. Mẫu `docs/tools/<tool>.md`

````markdown
# <Tên tool đầy đủ>

- **Phiên bản:** `<chuỗi version chép từ header log>` (<file log, dòng/ID thông báo>).
- **License:** <feature đã checkout, ví dụ `Genus_Synthesis`>. Ghi kèm giới hạn license nếu có (L-xx).
- **Môi trường trên Alma:**
  - <file env được source, biến môi trường đặc biệt, lý do (L-xx)>.
  - <các lưu ý khi chạy: `</dev/null`, `timeout`, `unset DISPLAY`, ...>.
- **Tài liệu dùng để kiểm cú pháp:** <`-help <cmd>`, `man <cmd>`, đường dẫn file help HTML>.

## <Mã bước, ví dụ S4b>: <mục tiêu của bước>

### File

| File | Vai trò |
|---|---|
| `<script driver .sh>` | <dựng môi trường, cd vào run dir, gọi tool> |
| `<script của tool .tcl/.do/.prj>` | <flow bên trong tool> |
| `<file đầu vào chính>` | <tạo từ bước nào> |

### Lệnh chạy

```bash
# <bước chuẩn bị nếu có>
<lệnh nguyên văn>

# chạy chính
<biến môi trường> bash <script driver>
#    bên trong: <dòng gọi tool thật, nguyên văn>
```

### Lệnh từng bước con trong `<script của tool>`, chép nguyên văn

```tcl
# 1. <tên bước con>
<lệnh và option đầy đủ>

# 2. <tên bước con>
<lệnh và option đầy đủ>
```

So với <template hoặc lần chạy trước>, đã thay đổi:
1. <option nào, giá trị cũ, giá trị mới, lý do>.

### Kết quả: run `<RUN_TAG>` (<điều kiện chạy: chu kỳ, corner, netlist>)

Log ở `<đường dẫn log>`. Thời gian chạy <x> s.

| Bước | Kết quả (trích từ log/report) |
|---|---|
| <bước con> | <số liệu, ID thông báo, cảnh báo đáng chú ý> |

Nhận xét:
- <đạt hay không đạt so với mục tiêu, và mục tiêu đó lấy từ đâu>.
- <cảnh báo cần theo dõi; điều gì là giả thuyết, chưa kiểm chứng>.

### Lỗi đã gặp
- <L-xx: một dòng tóm tắt>. Chi tiết trong `docs/PNR_LOG_vi.md`.

### Còn làm
- <việc tiếp theo của tool này>.
````

### Ví dụ điền sẵn (rút gọn từ `docs/tools/modus.md`)

````markdown
# Modus DFT Software Solution (ATPG)

- **Phiên bản:** `Version 20.10-p006_1, built Aug 20 2020` (TDA-014 trong log).
- **License:** `Modus_common_ui` (TFW-119).
- **Môi trường trên Alma:**
  - `source ~/modus_env.sh`. Không source `flow_config.sh`, vì nó làm mất `modus.lic` (TDA-011, L-03).
  - `QF_TCL_PATH=~/eda_overlay/modus201_tcl`, `unset DISPLAY`, chạy dưới `timeout`.
- **Tài liệu dùng để kiểm cú pháp:** `/opt/eda/cadence/MODUS201/doc/Modus_CommandHelp/<lệnh>.html`.

## S4b: ATPG stuck-at + transition

### Lệnh chạy

```bash
RUN_TAG=dft_p2p4 MODUS_TCL=$PWD/synthesis/v2/atpg_v2.tcl bash synthesis/v2/run_atpg_v2.sh
#    bên trong: timeout 7200 modus -file $MODUS_TCL </dev/null > logs/modus_atpg_v2.log 2>&1
```

### Lệnh từng bước con trong `synthesis/v2/atpg_v2.tcl`, chép nguyên văn

```tcl
# 1. logic model
build_model -cell sa_top -techlib $::env(SIM_LIB_FUNC) \
    -designsource $WORKDIR/sa_top.test_netlist.v -allowmissingmodules no -messagecounteach 100
# 2. fault model
build_faultmodel -includedynamic yes
```

So với template Genus, đã thay đổi:
1. `-allowmissingmodules` từ `yes` sang `no`: mọi cell phải có model.

### Kết quả: run `dft_p2p4` (netlist G5, 2.4 ns, không PLE)

| Bước | Kết quả |
|---|---|
| `create_logic_tests` | 378 sequence, static TCov 99.85% / ATCov 99.95% |
| `build_model` | `TEI-239 [Severe]`: UDP `altos_dff_sr_1` được mô hình lạc quan |

Nhận xét:
- Stuck-at ATCov 99.96% (sau khi có pattern transition) đạt mục tiêu ≥ 99%.
- PI/PO dynamic thấp: giả thuyết, chưa kiểm chứng.
````

---

## Phần B. Mẫu một mục lỗi trong `docs/PNR_LOG_vi.md`

Tiêu đề ghi theo dạng `## L-<số>. <Tool/bước>: <mô tả ngắn hiện tượng> (<trạng thái>)`. Trạng thái là một trong ba: `đã sửa`, `đã sửa bằng <cách>`, `ghi nhận, không sửa`.

````markdown
## L-xx. <Tool/bước>: <mô tả ngắn hiện tượng> (<trạng thái>)

- **Hiện tượng.** Chạy `<lệnh hoặc script nguyên văn>` thì <tool báo gì / kết quả sai ở đâu>.
  - Thông báo nguyên văn: `<ERROR (ID): ...>`.
  - <số liệu: số vi phạm, slack, số điểm fail...>.
- **Nguyên nhân.** <nguyên nhân gốc, đã kiểm chứng bằng cách nào>.
  - <vì sao đây là lỗi thiết kế, lỗi script hay giới hạn của môi trường>.
- **Cách sửa.**
  - Sửa ở `<file>`: <lệnh hoặc dòng cũ> thay bằng <lệnh hoặc dòng mới>.
  - <các cách đã thử nhưng không dùng, và lý do>.
- **Bằng chứng** (`<đường dẫn log hoặc report sau khi sửa>`, <thời gian chạy>):
  - <dòng log nguyên văn cho thấy đã hết lỗi>.
  - <số liệu sau khi sửa, đặt cạnh số liệu trước khi sửa>.
````

### Ví dụ điền sẵn (rút gọn từ L-23)

````markdown
## L-23. Genus: lệnh preserve flop đồng bộ không khớp flop nào, có từ S2 (đã sửa)

- **Hiện tượng.** Log G5 lần 1 và log synth thử S2 (`trial_a0_p2p4`) đều có `SYNC_FLOPS_PRESERVED = 0`.
- **Nguyên nhân.** `get_db insts -if {.name == sync_ff*}`: trong Genus 23.1, `.name` là đường dẫn đầy đủ (ví dụ `u_core/u_sync_enable/sync_ff1_reg[0]`), nên pattern không bao giờ khớp.
- **Cách sửa.** Dùng `.is_flop && (.base_name == sync_ff* || .base_name == rst_ff*)`, và báo `error` nếu danh sách rỗng.
- **Bằng chứng.** Log G5 lần 2 và 3 có `SYNC_FLOPS_PRESERVED = 20` (7 `sa_sync2` = 16 flop, cộng 2 `sa_rst_sync` × 2 flop).
````

---

## Checklist trước khi lưu

- [ ] Mọi lệnh đều chép từ script hoặc log, không gõ lại theo trí nhớ.
- [ ] Mỗi con số đều có đường dẫn report hoặc log đi kèm.
- [ ] Phiên bản tool và license đã ghi.
- [ ] Các điểm thay đổi so với template hoặc lần chạy trước đã liệt kê.
- [ ] Giả thuyết đã được đánh dấu rõ.
- [ ] Mỗi lỗi có link sang mục `L-xx`, và mục `L-xx` chỉ được viết sau khi lỗi đã sửa.
