#!/bin/bash
#=============================================================================
# flow_config.sh - single place for every tool / PDK path of the project.
# Usage (from ANY stage directory):    source ../flow_config.sh
#
# Defaults match the Alma (WSL2) server. Every path can be overridden from
# the environment on another site, e.g.
#     PDK_ROOT=/opt/pdk INNOVUS=innovus source flow_config.sh
#=============================================================================

# ---- 1. Cadence tools: load the user setup (~/.bashrc) only if not done yet ----
# PS1 must be set, otherwise ~/.bashrc returns early in a non-interactive shell.
if ! command -v xrun >/dev/null 2>&1; then
    PS1=x
    # shellcheck disable=SC1090
    source ~/.bashrc >/dev/null 2>&1
fi
# Innovus 23.1 to stay in sync with Genus 23.1 (wrapper ~/bin/innovus23)
export INNOVUS=${INNOVUS:-innovus23}

# ---- 2. Project root = directory containing this file ----
export PROJ_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ---- 3. gpdk045 / gsclib045 (read-only copy in ~/PDK/GPDK45) ----
export PDK_ROOT=${PDK_ROOT:-$HOME/PDK/GPDK45}
export GPDK=$PDK_ROOT/gpdk045_v_6_0
export GSCLIB=$PDK_ROOT/gsclib045_all_v4.8/gsclib045        # SVT standard cells

# Liberty - 1.0 V rail family
export LIB_SLOW=$GSCLIB/timing/slow_vdd1v0_basicCells.lib   # 0.90 V, 125 C -> setup
export LIB_FAST=$GSCLIB/timing/fast_vdd1v0_basicCells.lib   # 1.10 V,   0 C -> hold

# LEF
export LEF_TECH=$GSCLIB/lef/gsclib045_tech.lef
export LEF_MACRO=$GSCLIB/lef/gsclib045_macro.lef

# Parasitics
export QRC_TCH=$GSCLIB/qrc/qx/gpdk045.tch                  # same as lab QRC_Tech (MMMC=base)
export QRC_TYPICAL=$GPDK/qrc/typical/qrcTechFile           # MMMC=multi corners
export QRC_RCWORST=$GPDK/qrc/rcworst/qrcTechFile
export QRC_RCBEST=$GPDK/qrc/rcbest/qrcTechFile
export CAPTBL=$GPDK/soce/gpdk045.basic.CapTbl              # correct 45 nm cap table

# Layout / LVS views
# NOTE: the PDK streamOut.map stops at Metal9/Via8 (no Metal10/11, Via9/10).
# GDS export uses physical_design/config/streamOut_gpdk045*.map instead,
# which maps Metal10=152, Via9=151, Metal11=162, Via10=161 (gpdk045.layermap).
export STREAM_MAP=$GPDK/soce/streamOut.map
export STD_GDS=$GSCLIB/gds/gsclib045.gds
export STD_CDL=$GSCLIB/cdl/gsclib045.cdl

# ---- 4. Gate-level cell models (gsclib045, with specify blocks) ----
# Used for SDF back-annotated GLS and also for LEC / Modus (both ignore the
# specify blocks); the lab-only Conformal-generated functional copy is gone.
export SIM_LIB_TIMING=$GSCLIB/verilog/slow_vdd1v0_basicCells.v
export SIM_LIB_FUNC=$SIM_LIB_TIMING

# ---- 5. Design ----
export DESIGN=sa_top

# ---- 6. Run parameters (experiments) ----
# Defaults reproduce the 200 MHz baseline in the original directories.
#   CLK_PERIOD  ns, FUNC clock. I/O delays = 20 % / 10 % of it (max / min),
#               clock uncertainty stays absolute (constraints/gen_sdc.sh)
#   UTIL        core utilisation of 02_floorplan
#   MMMC        base  = 1 RC corner (.tch), OCV from 06_route on (as v1.0)
#               multi = rcworst/rcbest qrcTechFile corners, OCV + CPPR from
#                       placement, flat cell derate +-5 % (Phase 2)
#   RUN_TAG     empty = synthesis/dft_run + physical_design (baseline layout)
#               set   = synthesis/runs/<SYN_TAG> + physical_design/runs/<RUN_TAG>
#   SYN_TAG     synthesis run to use (default RUN_TAG): lets several PnR runs
#               (e.g. a UTIL sweep) share one netlist
export CLK_PERIOD=${CLK_PERIOD:-5.0}
export UTIL=${UTIL:-0.60}
export MMMC=${MMMC:-base}
export RUN_TAG=${RUN_TAG:-}
export SYN_TAG=${SYN_TAG:-$RUN_TAG}
if [ -n "$SYN_TAG" ]; then
    export SYN_RUN_DIR=$PROJ_ROOT/synthesis/runs/$SYN_TAG
else
    export SYN_RUN_DIR=$PROJ_ROOT/synthesis/dft_run
fi
if [ -n "$RUN_TAG" ]; then
    export PD_RUN_DIR=$PROJ_ROOT/physical_design/runs/$RUN_TAG
else
    export PD_RUN_DIR=$PROJ_ROOT/physical_design
fi
export SDC_DIR=$SYN_RUN_DIR/constraints     # generated, period-specific SDCs
case "$MMMC" in base|multi) ;; *) echo "flow_config: MMMC must be base or multi"; return 1 2>/dev/null || exit 1 ;; esac
