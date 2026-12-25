# 8×8 INT8 Systolic Array Accelerator — RTL-to-GDSII Signoff in 45 nm

Weight-stationary INT8 matrix-multiply core (64 MAC/cycle, 128 OPS/cycle) with
double-buffered weights, per-column requantization (bias, multiplier/shift,
zero-point, ReLU, INT32 bypass), valid/ready streaming with ICG stall, and an
APB3 CSR on an asynchronous PCLK (toggle handshake + 2FF synchronizers).
Taken from spec to signoff on Cadence gpdk045 / gsclib045 (SVT + LVT + HVT).

- Specification: [docs/SPEC_v2.md](docs/SPEC_v2.md) · verification plan: [docs/VPLAN_v2.md](docs/VPLAN_v2.md)
- Technical report (Vietnamese): [docs/PNR_REPORT_vi.md](docs/PNR_REPORT_vi.md)
- Issue log, 55 entries with symptom / root cause / fix / evidence: [docs/PNR_LOG_vi.md](docs/PNR_LOG_vi.md)
- Exact commands per tool: [docs/tools/](docs/tools/)

## Results (run `p3p4_u60_mvt`)

| Item | Result |
| :--- | :--- |
| Clock | **3.4 ns (294 MHz)**, PCLK 10 ns |
| Peak throughput | 37.65 GOPS |
| Area | 58,308 cells, 162,137 µm² std cell, die 602.6 × 602.1 µm, util 0.60 |
| Signoff STA (Tempus SI, Quantus signoff SPEF, 8 MMMC views, OCV + CPPR) | setup WNS **+10 ps**, TNS 0; hold WNS +9 ps; DRV 0, glitch 0 |
| Physical verification | PVS **LVS MATCH**; Innovus DRC / antenna / connectivity 0 |
| Gate-level simulation with signoff SDF | slow **14/14**, fast **14/14** PASS |
| LEC, routed netlist vs. synthesis | **9,050 / 9,050** equivalent |
| RTL verification | 65/65 tests, 99.76 % coverage; CDC/RDC clean with waivers |
| DFT / ATPG (Modus) | 9 chains, 8,756 flops; stuck-at 99.97 % ATCov, transition 96.74 % ATCov |
| Power (Voltus) | 12.07 mW static (activity 0.2); 12.98 mW vector-based from timed-GLS VCD |
| IR drop / EM | worst **6.04 mV (0.67 % VDD)**; power-grid EM and signal EM: 0 violations |

Open items accepted at signoff: hold margin below the 30 ps target, and 13
markers reported only by the PVS deck (12 antenna, 1 via stack). See section 8
of the report.

## Layout

| Final layout | Clock tree |
| :---: | :---: |
| ![Final layout](docs/img/sa_final_layout.png) | ![Clock tree](docs/img/sa_final_clock.png) |

| Dynamic IR drop, VDD (vector-based) | Dynamic IR drop, VSS (vector-based) |
| :---: | :---: |
| ![VDD IR](docs/img/sa_final_ir_vdd.png) | ![VSS IR](docs/img/sa_final_ir_vss.png) |

## Flow

| Step | Tool | Entry point |
| :--- | :--- | :--- |
| Lint, regression, coverage | Xcelium, VCS + URG, SpyGlass | `tb/v2/run_lint.sh`, `tb/v2/run_regress.sh` |
| CDC / RDC | Conformal CDC, SpyGlass CDC | `ccd/`, `spyglass/` |
| Synthesis + scan insertion | Genus (physical-aware, PLE) | `synthesis/v2/run_syn_dft.sh` |
| ATPG + pattern simulation | Modus, Xcelium | `synthesis/v2/atpg_v2.tcl`, `synthesis/v2/run_pattern_sim.sh` |
| Place & route | Innovus (Stylus) | `physical_design/v2/run_pnr_v2.sh 01 … 07s` |
| Signoff extraction / STA / signal EM | Quantus, Tempus, Innovus | stages `08q`, `08t`, `08e` |
| IR / EM / power | Voltus | stages `09p`, `09s`, `09d`, `09v` |
| DRC / LVS / antenna / fill | PVS | [docs/tools/pvs.md](docs/tools/pvs.md) |
| Timed gate-level simulation | Xcelium | `tb/v2/run_gls.sh` |
| Equivalence | Conformal LEC | `equivalence_checking/v2/run_lec_pnr.sh` |

The v1 design (200 MHz baseline and the 3.6 ns sweep) lives in the same history;
v2 sources are under the `v2/` subdirectories and `rtl/`.

The Cadence tools and the GPDK045 PDK are licensed and not distributed here — see [NOTICE.md](NOTICE.md).
