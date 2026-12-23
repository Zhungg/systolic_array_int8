# Xcelium (Cadence)

- **Phiên bản:** `XCELUMMAIN2309` (23.09), `/opt/eda/cadence/XCELUMMAIN2309/tools.lnx86/inca/bin/xrun`.
- **Dùng ở:**
  - S2 và S3: elaborate RTL để làm compiler lint thứ hai (gate G1).
  - S10 (sau này): GLS có SDF.
  - Không có `imc`, nên coverage dùng VCS + URG.

## Lệnh

```bash
xrun -q -elaborate -top sa_top -f files.f -l xrun.log     # trong tb/v2/run_lint.sh
```

## Kết quả

- 0 `*E`, 0 `*W` trên RTL S3 cuối.
- Lỗi cũ L-13 (`*W,STARMT` do `always @(*)` không có tín hiệu nhạy) đã sửa ở S2.
- G3 (S3): X-prop `-xprop F`, 13/13 PASS (xem `docs/PNR_LOG_vi.md`, bảng S3).

## S4c-1: mô phỏng pattern ATPG của Modus (zero delay, nạp scan parallel)

- **Script:** `synthesis/v2/run_pattern_sim.sh`. Dùng option xrun giống template Genus `test_scripts/run_fullscan_sim`. Template đó vẫn trỏ tới experiment cũ `sa_top_atpg` (ts1/ts2), nên script chạy riêng cho từng experiment của `atpg_v2.tcl`.
- **Lệnh:**
  ```bash
  RUN_TAG=s4a_p3p4 bash synthesis/v2/run_pattern_sim.sh
  # bên trong, cho mỗi exp trong sa_chain sa_static sa_dynamic (cwd = synthesis/v2_runs/s4a_p3p4):
  xrun +access+rwc +xmstatus +xm64bit \
       +TESTFILE1=./test_scripts/testresults/verilog/VER.FULLSCAN.<exp>.data.<scan|logic>.ex1.ts1.verilog \
       +HEARTBEAT +FAILSET +xmtimescale+1ns/1ps +xmoverride_timescale +xmseq_udp_delay+2ps \
       +libext+.v+.V+.z+.Z+.gz +xmlibdirname+./test_scripts/xcelium_<exp> \
       -l ./test_scripts/xrun_<exp>.log -v $SIM_LIB_FUNC \
       ./test_scripts/sa_top.test_netlist.v ./test_scripts/testresults/verilog/VER.FULLSCAN.<exp>.mainsim.v
  ```
- **Kết quả** (`test_scripts/xrun_<exp>.log`, dòng `Total Miscompares`):

  | Experiment | Số compare | Miscompare | Thời gian |
  |---|---|---|---|
  | `sa_chain` | 8756 | 0 | 22 s |
  | `sa_static` | 3591606 | 0 | 15 s |
  | `sa_dynamic` | 3983980 | 0 | 17 s |

## S4c-2: GLS zero delay của netlist scan với testbench S3

- **Script:** `tb/v2/run_gls.sh`. TB `tb/v2/tb_sa_top.sv` dùng `` `define GLS `` để:
  - Nối các chân scan ở chế độ chức năng: `scan_en = 0`, `scan_in_* = 0`, `scan_out_*` để hở.
  - Dựng lại các probe white-box từ net hoặc chân Q của flop còn trong netlist:
    - `busy_c`, `cfg_apply`, `enable_s`, `do_snap`, `bank_busy`, `rows_inside` vẫn còn tên.
    - `idle` = `rows_inside == 0`.
    - `en_q` = `en_q_reg.Q`.
    - `do_clear` = `cmd_go & \cmd_q_reg[0] .Q` (L-27).
  - `t_perf`: không preset counter về gần mức wrap, vì counter đã là flop. Phần kiểm tra wrap đã được RTL sim phủ.
  - `t_reset_mid`: chờ `cfg_pending` bằng cách đọc `STATUS[1]` qua APB.
  - Không compile `sa_sva.sv`, vì nó bind vào tín hiệu bên trong RTL.
- **Lệnh:**
  ```bash
  RUN_TAG=s4a_p3p4 SEEDS="1 2 3" bash tb/v2/run_gls.sh
  # bên trong: elaborate 1 lần, chạy nhiều test trên cùng snapshot
  xrun -64bit -sv -timescale 1ns/1ps -define GLS -nospecify -notimingchecks -access +r -top tb_sa_top \
       -v $SIM_LIB_FUNC synthesis/v2_runs/s4a_p3p4/outputs/sa_top_v2_dft.v tb/v2/sa_tb_pkg.sv tb/v2/tb_sa_top.sv \
       -elaborate -snapshot gls -xmlibdirname xcelium.d -l logs/elab.log
  xrun -R -snapshot gls -xmlibdirname xcelium.d +TEST=<test> +SEED=<seed> -l logs/<test>_s<seed>.log
  ```
- **Kết quả** (`tb/v2/work_gls/s4a_p3p4/summary.txt`):
  - Elaborate: 0 `*W`, 157728 primitive, 9139 register (gate-level thật).
  - **39/39 PASS** (13 test × seed 1..3).
  - Lần chạy đầu có 36/39: `t_perf` fail 3/3 vì probe `do_clear` đọc net `cmd_q[0]` bị đảo cực tính (L-27). Sau khi sửa probe, chạy lại đủ 39 test.
  - Kiểm tra nhánh RTL của TB sau khi sửa: `xrun ... -f <RTL> sa_tb_pkg.sv sa_sva.sv tb_sa_top.sv +TEST=t_smoke`, kết quả `TEST PASSED`, 0 `*E`.

## S4d: dump activity (TCF) cho phân tích công suất

- **TB:** thêm `` `define TB_TCLK `` để chu kỳ clk trong TB bằng chu kỳ SDC (3.4 ns); mặc định vẫn là 2.4 ns.
- **Test mới `t_power`:** stream dày, `c_ready` luôn 1, không có khoảng trống. Gồm 16 tile × 64 row; bank weight kế tiếp được nạp trong lúc tile hiện tại đang stream. RTL cũng PASS, 0 assertion fail.
- **Lệnh:**
  ```bash
  RUN_TAG=s4a_p3p4 TESTS=t_power TCF=1 TB_TCLK=3.4 PLUSARGS="+RATIO=294" bash tb/v2/run_gls.sh
  # chạy với -input run_t_power_s1.tcl, nội dung:
  #   dumptcf -scope tb_sa_top.dut -output t_power_s1.tcf -overwrite
  #   run
  #   exit
  ```
- **Kết quả:**
  - clk 3.40 ns, pclk 9.996 ns.
  - 1024 row vào, 1024 row ra.
  - TCF `duration` 4.6053e+09 fs, tương đương 1354.5 cycle.
  - `a_valid` có xác suất 0.756.
  - File: `tb/v2/work_gls/s4a_p3p4_t3.4/t_power_s1.tcf`.
