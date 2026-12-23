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
