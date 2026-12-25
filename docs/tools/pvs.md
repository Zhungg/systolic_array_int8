# PVS (Cadence Pegasus Verification System): DRC / LVS signoff

- **Phiên bản:** `pvs 25.10-p072 64 bit` (lấy từ header `pvs_drc.log`).
- **Rule deck:** `$GPDK/pvs/pvlDRC.rul` (562 rule) và `$GPDK/pvs/pvlLVS.rul` của gpdk045.
- **Dùng ở:** S0, chạy trên layout v1 3.6 ns (`physical_design/runs/p3p6_u60_multi/results/sa_top_final.gds`). Sẽ dùng lại ở S11 cho layout v2.
- **Thư mục chạy:** `~/s0_tooltest/pvs_drc`, `~/s0_tooltest/pvs_lvs5` (ngoài repo).

## DRC

Chuẩn bị rule file: thay tên cell và file GDS trong rule mẫu.

```bash
cp .../results/sa_top_final.gds .
sed -e 's#"CELLNAME.gds"#"sa_top_final.gds"#; s#"CELLNAME"#"sa_top"#; s#"CELLNAME.db"#"sa_top.drc.db"#' \
    $GPDK/pvs/pvlDRC.rul > pvlDRC.rul
/usr/bin/time -v pvs -drc -dp 2 -top_cell sa_top -gds sa_top_final.gds pvlDRC.rul </dev/null > pvs_drc.log 2>&1
```

Kết quả: `Total DRC Results : 0`, chạy 45 s.

## LVS

Schematic gồm CDL của std cell và netlist Verilog chỉ giữ `module sa_top` (L-09). Thêm `lvs_delete_cell` cho filler (L-11). So sánh flat (L-10).

```bash
awk '/^module /{keep=($2=="sa_top")} keep{print} /^endmodule/{keep=0}' $R/sa_top_postroute_pg.v > sa_top_lvs.v
cp $GPDK/pvs/pvs_control_file .
sed -e 's#^// *layout_path "CELLNAME.gds" gdsii;#layout_path "'$R'/sa_top_final.gds" gdsii;#' \
    -e 's#^// *layout_primary "CELLNAME";#layout_primary "sa_top";#' \
    -e 's#^// *schematic_path "CELLNAME.spice" spice;#schematic_path "'$STD_CDL'" cdl;\nschematic_path "'$W'/sa_top_lvs.v" verilog;#' \
    -e 's#^// *schematic_primary "CELLNAME";#schematic_primary "sa_top";#' $GPDK/pvs/pvlLVS.rul > pvlLVS.rul
echo "lvs_delete_cell FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64;" >> pvlLVS.rul
pvs -lvs -dp 2 -spice sa_top.lay.sp pvlLVS.rul </dev/null > pvs_lvs.log 2>&1
```

Kết quả: `Run Result : MATCH`. Mỗi bên có 251519 device sau reduction, 85364 net, 338 pin. Chạy 98 s, peak 895 MB. Rule file chạy được lưu ở `~/s0_tooltest/pvlLVS_sa_top_working.rul`.

## Lỗi đã gặp

Xem `docs/PNR_LOG_vi.md`:
- L-09: stub Verilog của std cell đè lên subckt CDL.
- L-10: chế độ `-automatch` làm cell mất PMOS, phải chuyển sang so sánh flat.
- L-11: filler rỗng trong netlist.

---

# v2 (S5h): PVS trên layout v2

Môi trường: `pvs` trong PATH (`/home/EDA/bin/pvs`, bản cài `/opt/eda/cadence/PVS251`). Deck của gpdk045 nằm ở `$GPDK/pvs/` (`pvlDRC.rul`, `pvlLVS.rul`, `pvlFILL.rul`, `pvlAnt.rul`, `pvs_control_file`). Deck không bao giờ được sửa trong PDK: script copy deck vào thư mục chạy rồi `sed`.

Script nằm ở `physical_design/v2/pvs/`; thư mục chạy là `physical_design/v2_runs/<RUN_TAG>/pvs/`.

## S5h-1: DRC (`run_pvs_drc.sh`)

### Lệnh

```bash
RUN_TAG=p3p4_u60_mvt [TAG=prefill] [GDS=<file>] bash physical_design/v2/pvs/run_pvs_drc.sh
```

Bên trong script:

```bash
sed -e "s#\"CELLNAME.gds\"#\"$GDS\"#; s#\"CELLNAME\"#\"sa_top\"#; s#\"CELLNAME.db\"#\"sa_top.drc.db\"#" \
    -e 's#^//\#define CHECK_DENSITY#\#define CHECK_DENSITY#' $GPDK/pvs/pvlDRC.rul > pvlDRC.rul
pvs -drc -dp 4 -top_cell sa_top -gds "$GDS" pvlDRC.rul
# toạ độ lỗi via stack (µm) -> viastack_pts.txt, đầu vào của 06v_viafix.tcl (L-38)
awk 'NF==1 && $1 ~ /^[A-Za-z]/ {r=$1; next} r ~ /^VIAk\.X\.3_VIAk\.X\.4/ && /^p / {getline; printf "%s %.3f %.3f\n", r, $1/2000, $2/2000}' sa_top.drc.db > viastack_pts.txt
grep '^RULECHECK' result.sum | grep -v 'Total Result      0 '
```

- `CHECK_DENSITY` được bật. Ở v1 (S0) dòng `//#define CHECK_DENSITY` bị comment, tức "DRC 0" của v1 không kiểm density.
- Kết quả nằm ở `pvs/drc_<TAG>/result.sum`, `sa_top.drc.db` (ascii, đơn vị DB 2000/µm) và `pvs_drc.log`.
- Mỗi lần chạy mất khoảng 70–80 s (`-dp 4`). Total Original Geometry 542357 (lần đầu).

### Kết quả theo từng bản (trước metal fill)

| Bản | Thư mục | `VIAk.X.3*` (M1→M6 / M2→M7 / M3→M8) | Density | Tổng |
|---|---|---|---|---|
| Clock M5–M8, via đơn cut | `drc_prefill_l38` | 373 / 57 / 17 | 14 | 461 |
| + NDR `min_cut 2` | `drc_prefill_l38b` | 226 / 44 / 17 | 14 | 301 |
| Clock M3–M5 | `drc_prefill_l38c` | 27 / 9 / 0 | 14 | 50 |
| + 06v (2 vòng) | `drc_prefill` | **0 / 0 / 0** | 14 | **14** |

Density ở bản cuối: `METAL1.D.1` 2, `METAL2..11.D.1` mỗi rule 1, `OXIDE.D.1` 1, `OXIDE.D.2` 1. Lỗi metal sẽ được xử lý bằng metal fill. Lỗi oxide là **waiver/giới hạn** (người dùng đồng ý ngày 2026-12-24): deck fill của PDK chỉ fill metal M1–M11, không có fill oxide/active.

### Probe Innovus dùng để phân loại lỗi (L-38)

- `physical_design/v2/scripts/probes/via_probe.tcl`, chạy với env `PTS=<viastack_pts.txt>`. Tại mỗi điểm, `get_obj_in_area -areas <box> -obj_type via`, rồi `.net.name` và `.is_clock`.
- `via_probe2.tcl`: in `.via_def.name` (ví dụ `M2_M1_1x2_VV_C`) để xem số cut và hướng via.

## S5h-2: metal fill (`run_pvs_fill.sh`, L-40)

```bash
RUN_TAG=p3p4_u60_mvt bash physical_design/v2/pvs/run_pvs_fill.sh
```

Bên trong script (bản copy của `$GPDK/pvs/pvlFILL.rul`):

```bash
sed -e 's#^and prBoundary prBoundary L99999;#//&#' -e 's#^not prBoundary L99999 bulk;#//&#' \
    -e 's#^//create_polygon 0 0 282.565 148.000  bulk;.*#extent bulk;#' \
    -e '<proc fill: rect_gen ... ${layer}_FRAWR; exte ${layer}_FRAWR ${layer}_FRAWR -lt 0.07|0.20 -output region ${layer}_FV;
         select -interact -not ${layer}_FRAWR ${layer}_FV ${layer}_FOK; rule ${layer}_FILL { copy ${layer}_FOK; }>' \
    $GPDK/pvs/pvlFILL.rul > pvlFILL.rul
pvs -drc -dp 4 -top_cell sa_top -gds <sa_top_final.gds> pvlFILL.rul      # -> fill.gds (fill ở datatype 5)
```

Đã thử trước khi chốt (thư mục `pvs/filltry/`, `pvs/filltry2/`):

| Cách xác định vùng fill | Kết quả |
|---|---|
| `layer_map 235` (DIEAREA) thay cho 99 | `LAYER prBoundary ... 0`, không sinh fill |
| `create_polygon bulk 0 0 602.6 602.11;` | `CREATE_POLYGON: Invalid arguments` |
| `create_polygon 0 0 602.6 602.11 bulk;` | `Undefined layer 'bulk'` |
| `create_polygon bulk` với 4 đỉnh | `CREATE_POLYGON: Invalid arguments` |
| **`extent bulk;`** | Sinh fill bình thường |

| Bộ lọc fill-fill | Metal1 / Metal3 |
|---|---|
| Không lọc | 943344 / 1563941 (DRC sau fill: 4 lỗi `METAL3.SP.1.1`) |
| `-lt f2f` (0.12) | 41339 / 124053 (xoá gần hết, bỏ) |
| **`-lt` spacing min của DRC (0.07, M10/M11 0.20)** | 943344 / 1563933 |

## S5h-3: DRC sau fill

```bash
RUN_TAG=p3p4_u60_mvt TAG=postfill FILL_GDS=<run>/pvs/fill/fill.gds bash physical_design/v2/pvs/run_pvs_drc.sh
# deck: layout_path <gds>; layout_path <fill.gds>; layout_allow_duplicate_cell YES;  (không có -gds trên command line)
# pvs -drc -dp 4 pvlDRC.rul
```

Kết quả (`pvs/drc_postfill`, 295 s): `LAYER Metal1 ... 960769` (trước fill là 24265, chứng tỏ đã merge). **`Total DRC Results : 2`**, chỉ còn `OXIDE.D.1` và `OXIDE.D.2` (waiver: PDK không có fill oxide). `VIASTACK_POINTS 0`.

## S5h-4: LVS (`run_pvs_lvs.sh`, L-42, L-43)

```bash
RUN_TAG=p3p4_u60_mvt bash physical_design/v2/pvs/run_pvs_lvs.sh
# 1. netlist: giữ mọi module không phải .SUBCKT trong 3 CDL (v2 có phân cấp, L-42)
cat $CDLS | awk 'toupper($1)==".SUBCKT"{print $2}' | sort -u > cdl_cells.txt
awk 'NR==FNR{cell[$1]=1; next} /^module /{m=$2; sub(/\(.*/,"",m); keep=!(m in cell)} keep{print} /^endmodule/{keep=0}' \
    cdl_cells.txt $D/results/sa_top_postroute_pg.v > sa_top_lvs.v
# 2. deck: cp $GPDK/pvs/pvs_control_file . ; sed pvlLVS.rul:
#    layout_path <gds> gdsii; layout_primary "sa_top";
#    schematic_path gsclib045.cdl / gsclib045_lvt.cdl / gsclib045_hvt.cdl cdl; schematic_path sa_top_lvs.v verilog;
#    schematic_primary "sa_top";
#    lvs_delete_cell FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64 FILL1LVT FILL1HVT;   (FILL1LVT/HVT: L-44)
#    lvs_delete_cell <module rỗng: "module X ();" + "endmodule">;
pvs -lvs -dp 4 -spice sa_top.lay.sp pvlLVS.rul
grep -E 'Run Result|Run Summary' sa_top.lvsrpt.cls
```

| Lần | GDS | Kết quả |
|---|---|---|
| 1 | 07 | `LVS ABORT`: `NVN-14000 Instance master 'sa_core_...' could not be found` (netlist chỉ giữ `sa_top`) |
| 2 | 07 | `MISMATCH`: subtype (layout toàn SVT, L-43) + 2 module `RC_CG_MOD_*` rỗng. Net 178,389 = 178,389, pin 498 = 498 |
| 3 | 07s | **`MATCH`**, 343 s, 510,190 device, 178,389 net, 498 pin, ERC rỗng |
| 4 | 07 sau L-44 | `MISMATCH`: `** missing inst **` `FILLER_T_0_*` (FILL1LVT/HVT chưa nằm trong `lvs_delete_cell`) |
| 5 | 07 sau L-44 | **`MATCH`**, 318 s, 505,826 device, 176,207 net, 498 pin, ERC rỗng |

Kiểm tra lớp GDS không cần tool (perl, đọc record `LAYER` 0x0D02 / `DATATYPE` 0x0E02 / `SNAME` 0x1206):
GDS PDK `INVX1LVT: ... 26/0 27/0`; GDS 07 `INVX1LVT: SREF:INVX1` (lỗi); GDS 07s `INVX1LVT: ... 26/0:1 27/0:1`.

## S5h-5: chạy lại DRC, fill, antenna, LVS trên GDS có lớp Vt (L-44)

Chuỗi `chain_l44b.sh` chạy trong run dir, sau 06v + 07:

```bash
TAG=prefill bash physical_design/v2/pvs/run_pvs_drc.sh
bash physical_design/v2/pvs/run_pvs_fill.sh
TAG=postfill FILL_GDS=$PWD/$D/pvs/fill/fill.gds bash physical_design/v2/pvs/run_pvs_drc.sh
bash physical_design/v2/pvs/run_pvs_ant.sh
bash physical_design/v2/pvs/run_pvs_lvs.sh
```

| Bước | GDS 07s (trước L-44) | GDS 07 sau L-44 |
|---|---|---|
| DRC trước fill | 2846: SP.1 NLVT/PLVT 1000 mỗi rule (đã chạm giới hạn), NHVT/PHVT 409, X.2 N/PLVT 4, VIAk 6, density | **14**, chỉ density, `VIASTACK_POINTS 0` |
| DRC sau fill | 2834 | **2**: `OXIDE.D.1`, `OXIDE.D.2` |
| Antenna | 106 | 105: ANT.4.M4 59, M5 21, M6 2, M7 1, ANT.5.V3 22 (L-41) |
| LVS | MATCH | MATCH (lần 5 ở bảng S5h-4) |

## S5h-6: antenna với diode theo contact (L-41) và fill Oxide bằng DECAP2 (L-45)

```bash
RUN_TAG=p3p4_u60_mvt bash physical_design/v2/pvs/run_pvs_ant.sh               # deck PDK -> pvs/ant
RUN_TAG=p3p4_u60_mvt DIODE=cont bash physical_design/v2/pvs/run_pvs_ant.sh    # -> pvs/ant_cont
# DIODE=cont: 2 dòng trong deck
#   select -interact metal1_conn diff_diode -gt 1 L90713;  ->  select -interact metal1_conn cont_diode L90713;
#   select -interact metal1_conn L28904 L77036;            ->  select -interact metal1_conn cont_diode L77036;
```

Gỡ lỗi (`pvs/ant_dbg`, chỉ dùng để chẩn đoán):

```bash
# giá trị theo từng net: thêm vào rule ANT.4.M4
#   "(area(metal4_conn)/area(gate))" -rdb "m4.rdb" -by_layer metal4_conn gate;
# M1 bị coi là diode trên 1 cell:
#   rule DBG.M1D_POLY { select -interact metal1_with_diode cont_poly; }
pvs -drc -dp 1 -top_cell SDFFQX1HVT -gds gsclib045_hvt.gds e.rul
# mật độ Oxide (pvs/ox_dbg): header lấy từ pvlDRC.rul (input_scale/grid/unit/layer_def/layer_map)
#   rule OXD.CHIP { density Oxide -lt 1.0 -rdb chip.rdb; }
#   rule OXD.WIN  { density Oxide -lt 1.0 -window 300.0 -step 150.0 -rdb win.rdb; }
```

| Bước | Trước | Sau L-41 + L-45 (`chain_l45`) |
|---|---|---|
| DRC trước fill | 14 (density, gồm OXIDE.D.1/D.2) | 10 (METAL2..11.D.1), `VIASTACK_POINTS 0` |
| DRC sau fill | 2 (`OXIDE.D.1/D.2`, Oxide 19.35 %) | **0** |
| Antenna deck PDK | 105 | 93 (chân CK bị coi là diode) |
| Antenna `DIODE=cont` | 20 | **0** |
| LVS | MATCH 505,826 device | **MATCH** 505,892 device, 176,239 net |
