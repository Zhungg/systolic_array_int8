# Voltus (SSV231, Voltus 23.10)

- **Chạy:** `run_pnr_v2.sh` chọn `voltus -stylus -no_gui -batch` cho các stage `09*`.
- **Script:**
  - Phần chung: `physical_design/v2/scripts/voltus_common.tcl`.
  - Layermap: `physical_design/v2/voltus/lefdef.layermap` (L-50).
- **Corner:** `FUNC_SETUP_VIEW` (slow 0.9 V, 125 °C, `RC_WORST_125`), SPEF signoff của 08q.
- **Nguồn áp:** điểm giữa mỗi cạnh core ring (Metal11 trên/dưới, Metal10 trái/phải), 4 điểm cho mỗi net. Đây là giả định, vì block không có pad.
- **Cổng của runner cho `09*`:**
  - Bỏ qua 2 lỗi do đọc DB của Innovus: `IMPSYT-6790 root.init` và `IMPTCM-48 extraRowPattern`.
  - Fail stage nếu có `^Error (in|while) ` (lỗi của rail engine, L-54).

```bash
RUN_TAG=p3p4_u60_mvt VT=multi CLK_PERIOD=3.4 bash physical_design/v2/run_pnr_v2.sh 09p 09s 09d
RUN_TAG=p3p4_u60_mvt VT=multi CLK_PERIOD=3.4 bash physical_design/v2/run_pnr_v2.sh 09v                                  # profile
VCD_WINDOW="2949.568 2966.568" RUN_TAG=p3p4_u60_mvt VT=multi CLK_PERIOD=3.4 bash physical_design/v2/run_pnr_v2.sh 09v   # vector-based
```

## S7a: thư viện PGV (`09p_pgv.tcl`, L-50)

```tcl
read_db $DB(final)
set_pg_library_mode -cell_type techonly -extraction_tech_file $QRC_RCWORST -lef_layer_map physical_design/v2/voltus/lefdef.layermap \
    -power_pins {VDD 0.9} -ground_pins VSS -filler_cells {FILL*} -decap_cells {DECAP2} -temperature 125
write_pg_library -out_dir voltus/pgv/techonly
set_pg_library_mode -cell_type stdcells ... -cells_file voltus/pgv/cells.txt \
    -spice_subckts {gsclib045.cdl gsclib045_lvt.cdl gsclib045_hvt.cdl} -spice_models $GPDK/models/spectre/gpdk045.scs -spice_corners {tt}
write_pg_library -out_dir voltus/pgv/stdcells
check_pg_library ... -summary -report -out_dir reports/voltus/pgv/<lib>
```

- **Kết quả** (`logs/09p_pgv.log1`): 186 cell. View chỉ có Early; EM và IR dùng lại Early.
- **Lần 1** (`09p_pgv.log`): `VOLTUS_LGEN-3228`, do layermap ghi `via1` trong khi qrcTechFile ghi `Via1`.

## S7b: power và rail tĩnh, EM lưới nguồn, Reff (`09s_static.tcl`)

```tcl
read_db $DB(final) ; read_spef -rc_corner $rc results/spef/sa_top_$rc.spef     ;# 4 RC corner (L-54 số 1)
set_db power_method static ; set_db power_view FUNC_SETUP_VIEW ; set_db power_write_static_currents true
set_default_switching_activity -input_activity 0.2 -period 3.4 ; propagate_activity
report_power -out_file reports/voltus/static/power.rpt          ;# static_VDD/VSS.ptiavg ghi cạnh file này (L-54 số 2)
set_rail_analysis_config -method static -accuracy hd -analysis_view FUNC_SETUP_VIEW -power_grid_libraries {techonly.cl stdcells.cl} \
    -extraction_tech_file $QRC_RCWORST -temperature 125 -voltage_source_search_distance 50 \
    -ict_em_models voltus/GPDK045_rcworst_em.ict -avg_em_analysis true -enable_rlrp_analysis true   ;# ICT chỉ có em_model (L-54 số 3)
set_pg_nets -net VDD -voltage 0.9 -threshold 0.855 ; set_pg_nets -net VSS -voltage 0 -threshold 0.045
set_rail_analysis_domain -domain_name ALL -power_nets VDD -ground_nets VSS
set_power_pads -net VDD -format xy -file voltus/pads/sa_VDD.pp ; set_power_pads -net VSS -format xy -file voltus/pads/sa_VSS.pp
set_power_data -format current {static_VDD.ptiavg static_VSS.ptiavg}
report_rail -type domain -output_dir voltus/static_rail ALL
report_resistance -domain_name ALL -output_dir voltus/reff
```

| Lần | Log | Kết quả |
|---|---|---|
| 1 | `09s_static.log` | `IMPDBTCL-248 'rc_corner' ... 'delay_corner'` |
| 2 | `09s_static.log1` | `VOLTUS-1322` thiếu `static_VDD.ptiavg` |
| 3 | `09s_static.log2` | IR ra số, nhưng `Error while parsing ... GPDK045_rcworst.ict ... Near token: diffusion`, EM bị bỏ qua |
| 4 | `09s_static.log3`, 218 s | 12.068 mW. IR VDD 1.54 mV / VSS 1.652 mV. J/Jmax tối đa 0.341 / 0.366, 0 vi phạm. Reff 2.64–16.62 Ω. Grid integrity 0 lỗi |

## S7d: power và rail động vectorless (`09d_dynamic.tcl`)

```tcl
set_db power_method dynamic_vectorless ; set_db power_output_dir voltus/dynamic_power
set_default_switching_activity -input_activity 0.2 -period 3.4 ; propagate_activity
set_dynamic_power_simulation -period 6.8ns -resolution 10ps
report_power -out_file power.rpt                ;# tương đối so với power_output_dir (L-54 số 4), sau đó file copy sang reports/voltus/dynamic
set_rail_analysis_config -method dynamic -accuracy hd ... ; set_dynamic_rail_simulation -resolution 10
set_power_data -format current {voltus/dynamic_power/dynamic_VDD.ptiavg dynamic_VSS.ptiavg}
report_rail -type domain -output_dir voltus/dynamic_rail ALL
```

**Kết quả** (`09d_dynamic.log1`, chạy lại có report ở `chain_09d_rpt.out`):
- Công suất 11.907 mW.
- IR VDD 5.71 mV (metal1), VSS 5.25 mV (metal10; `VSS.main.rpt` 5.505 mV).
- Decap đặt sẵn 0.126 nF.

## S7e: vector profile và rail theo vector (`09v_vector.tcl`)

```tcl
# không có VCD_WINDOW
set_db power_method vector_profile ; set_db power_output_dir voltus/vector_profile
read_activity_file -format VCD -scope tb_sa_top.dut tb/v2/work_gls/p3p4_u60_mvt_sdf_slow_t3.4/t_power_s1.vcd
report_power -time_based_report -out_file profile.rpt
# VCD_WINDOW="t0 t1"
set_db power_method dynamic_vectorbased ; set_db power_output_dir voltus/vector_power
read_activity_file -format VCD -scope tb_sa_top.dut -start ${t0}ns -end ${t1}ns <vcd>
set_dynamic_power_simulation -resolution 20ps ; set_dynamic_rail_simulation -resolution 20   ;# 10 ps: 1700 bước > 1000 (L-54 số 5)
report_rail -type domain -output_dir voltus/vector_rail ALL
```

| Lần | Log | Kết quả |
|---|---|---|
| profile | `09v_vector.log`, 195 s | 100 % net được annotate, VCD 4608.7 ns, bước 46.087 ns. Công suất tối đa 13.61 mW ở 2949.568–2995.655 ns. Lần chạy này trước bản sửa L-54 số 4: report nằm ở `voltus/vector_profile/home/.../reports/voltus/vector/profile.rpt` |
| vector 1 | `09v_vector.log1` | `VOLTUS_RAIL-5073: The number of steps 1700 exceeds the limit of 1000` |
| vector 2 | `09v_vector.log2`, 388 s | cửa sổ 2949.568–2966.568 ns (5 chu kỳ), 12.977 mW. IR VDD 5.76 mV / VSS 5.46 mV (`VSS.main.rpt` 6.041 mV), 0 vi phạm |
