# VCS + URG (Synopsys): mô phỏng, assertion, coverage

- **Phiên bản:** VCS `V-2023.12-SP2_Full64`, URG `V-2023.12-SP2`.
- **License:** `SNPSLMD_LICENSE_FILE=27080@<license_server>`, chỉ đặt trong script chạy (L-12).
  - **Không có `VCS-ELITE-RUNTIME`**, nên không dùng được `-cm_tgl mda` và `-cm_noconst`. Xem L-22.
- **Dùng ở:**
  - S2: smoke.
  - S3: lint G1, regression G2, coverage.
- **File:**
  - `tb/v2/run_regress.sh`: compile, chạy 13 test × seed, URG.
  - `tb/v2/run_lint.sh`: xrun cộng VCS `+lint`.
  - TB gồm `tb/v2/sa_tb_pkg.sv`, `tb/v2/sa_sva.sv`, `tb/v2/tb_sa_top.sv`.

## Lệnh

```bash
bash tb/v2/run_lint.sh
bash tb/v2/run_regress.sh                       # 13 test × seed 1..5, coverage, URG
TESTS="t_smoke" SEEDS="1" NOCOV=1 bash tb/v2/run_regress.sh
```

Lệnh bên trong:

```bash
# lint
vcs -full64 -sverilog +lint=all,noVCDE -top sa_top -f files.f -l vcs.log
# compile có coverage (cm_hier.cfg: "+tree tb_sa_top.dut" và "-module sa_sva")
vcs -full64 -sverilog -timescale=1ns/1ps -assert svaext -top tb_sa_top -f files.f \
    -cm line+cond+tgl+fsm+branch+assert -cm_dir simv.vdb -cm_hier cm_hier.cfg -l logs/compile.log
# chạy
./simv +TEST=<t> +SEED=<s> -cm line+cond+tgl+fsm+branch+assert -cm_name <t>_s<s> -l logs/<t>_s<s>.log
# gộp coverage
urg -full64 -dir simv.vdb -format both -report urgReport -log logs/urg.log
```

Coverage của RTL chỉ tính trên `tb_sa_top.dut`, không tính module SVA bind. Code chỉ dùng cho mô phỏng được bọc bằng `// VCS coverage off/on`.

Kết quả và số coverage nằm trong `docs/PNR_LOG_vi.md` (S3).
