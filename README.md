# 8×8 INT8 Weight-Stationary Systolic Array — RTL-to-GDSII in 45 nm

Matrix-multiply accelerator core (`C = A × W`, int8 × int8 → int32, 64 MACs/cycle)
with Gemmini-style double-buffered weights, taken through the Cadence digital
flow on gpdk045 / gsclib045: Xcelium → Genus + DFT → Modus → Conformal →
Innovus → Assura DRC/LVS. Flow scripts are derived from
[ALU_32b](https://github.com/Zhungg/ALU_32b).

- Specification: [docs/SPEC.md](docs/SPEC.md)
- Run order and checkpoints: [docs/RUNBOOK_vi.md](docs/RUNBOOK_vi.md)

## Results at a glance
| Item | Result |
| :--- | :--- |
| Target clock | 200 MHz functional · 20 MHz scan shift |
| Functional verification | _TBD_ |
| Synthesis (Genus, slow 0.9 V/125 °C) | _TBD_ |
| DFT / ATPG | 8 chains · _TBD_ |
| Post-route setup / hold | _TBD_ |
| DRC / LVS (Assura) | _TBD_ |
| Power / IR drop (Voltus static) | _TBD_ |

## Repository layout
```
rtl/                  sa_pe.v, sa_array.v, sa_top.v
tb/                   tb_sa_top.v (self-checking, RTL + gate level)
constraints/          func 200 MHz, func add-on after DFT, scan 20 MHz
simulation/           run_rtl.sh (+coverage), run_gls.sh
synthesis/            genus_dft.tcl, run_synth_dft.sh, run_atpg.sh
equivalence_checking/ sa_dft_lec.do, run_lec.sh
physical_design/      run_pnr.sh + scripts/01_init … 08_rail, mmmc.tcl, config/*.map
flow_config.sh        tool / PDK paths
```

## Quick open-source check
`make sim` (Icarus) · `make lint` (Verilator)

The Cadence tools and the GPDK045 PDK are licensed and not distributed here — see [NOTICE.md](NOTICE.md).
