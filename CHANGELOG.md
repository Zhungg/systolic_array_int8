# Changelog

## v1.0 (2026-10-30) - frozen baseline for the 10 h RTL-to-GDSII run
- RTL: sa_pe / sa_array / sa_top, 8x8 INT8 WS, double-buffered weights, MAC_PIPE option.
- TB: self-checking, expected-row FIFO, double-buffer overlap, bubbles, async reset.
- SDC: 200 MHz func, func DFT add-on, 20 MHz scan.
- Genus DFT (8 chains, OAI32X1 dont_use), Conformal LEC, Modus ATPG wrappers.
- Innovus batch 01..08 (init, floorplan + computed pin pitch, power, place, CTS + hold,
  route + hold, finish/export/GDS, Voltus static IR).
- Report tree aligned with ALU_32b `physical_design/signoff/`.
- From the ALU_32b handover: PG netlist via `saveNetlist -phys -includePowerGround`,
  one-view-per-file SDF export, GLS verdict from the testbench line, no standalone Tempus
  (licence features missing).
