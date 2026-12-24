#!/bin/bash
#=============================================================================
# make_mvt_libs.sh - LVT/HVT liberty copies with unique library names (L-36)
#
# gsclib045, gsclib045_lvt and gsclib045_hvt all declare library(slow_vdd1v0)
# / library(fast_vdd1v0). After read_db, Innovus binds the SDC
# "set_driving_cell -lib_cell BUFX2" to the wrong one (IMPCTE-285 "Could not
# locate cell BUFX2 in library slow_vdd1v0"). The PDK is read only here: the
# copies go to physical_design/v2_libs/ (not in git) with the library renamed
# slow_vdd1v0_lvt, fast_vdd1v0_hvt, ... Nothing else in the files changes.
#   usage: bash physical_design/v2/make_mvt_libs.sh   (needs flow_config.sh env)
#=============================================================================
set -e
: "${LIB_SLOW:?source flow_config.sh first}" "${PROJ_ROOT:?}"
GSC=$(dirname "$(dirname "$(dirname "$LIB_SLOW")")")
OUT=$PROJ_ROOT/physical_design/v2_libs
mkdir -p "$OUT"
for v in lvt hvt; do
    for c in slow fast; do
        src=$GSC/gsclib045_$v/timing/${c}_vdd1v0_basicCells_$v.lib
        dst=$OUT/${c}_vdd1v0_basicCells_$v.lib
        sed "s/^library (${c}_vdd1v0) {/library (${c}_vdd1v0_$v) {/" "$src" > "$dst"
        n=$(grep -c "^library (${c}_vdd1v0_$v) {" "$dst")
        [ "$n" = 1 ] || { echo "*** $dst: renamed library line found $n times"; exit 1; }
        d=$(diff "$src" "$dst" | grep -c '^[<>]' || true)
        [ "$d" = 2 ] || { echo "*** $dst differs from $src in $d lines (expected 2)"; exit 1; }
        echo "MVT_LIB $dst ($(grep -m1 '^library (' "$dst"))"
    done
done
# LEF copies with FOREIGN = macro name (L-43). gsclib045_{lvt,hvt}_macro.lef
# have "MACRO INVX1LVT ... FOREIGN INVX1 0 0 ;" in all 487 macros: write_stream
# then writes INVX1LVT as a wrapper (SREF INVX1, SVT), drops the real INVX1LVT
# of gsclib045_lvt.gds as a duplicate (IMPOGDS-4003) and the GDS has no Vt
# layers (PVS LVS: every MOS extracted as G45[NP]1SVT). Only FOREIGN changes.
for v in lvt hvt; do
    src=$GSC/gsclib045_$v/lef/gsclib045_${v}_macro.lef
    dst=$OUT/gsclib045_${v}_macro.lef
    awk '/^MACRO /{m=$2} /^ *FOREIGN /{sub(/FOREIGN [^ ]+/, "FOREIGN " m)} {print}' "$src" > "$dst"
    nm=$(grep -c '^MACRO ' "$dst")
    bad=$(awk '/^MACRO /{m=$2} /^ *FOREIGN /{if ($2 != m) n++} END{print n+0}' "$dst")
    d=$(diff "$src" "$dst" | grep -c '^>' || true)
    [ "$bad" = 0 ] && [ "$d" = "$nm" ] || { echo "*** $dst: $bad FOREIGN != MACRO, $d lines changed for $nm macros"; exit 1; }
    echo "MVT_LEF $dst ($nm macros, $d FOREIGN lines fixed)"
done
