#!/bin/bash
#=============================================================================
# run_pvs_fill.sh - metal fill with the gpdk045 PVS fill deck (S5h)
#   usage: RUN_TAG=p3p4_u60_mvt [GDS=<file>] bash physical_design/v2/pvs/run_pvs_fill.sh
#   deck : $GPDK/pvs/pvlFILL.rul copied; fill region = extent of the layout
#          (see below, L-40). Note: the deck reads prBoundary
#          read from GDS 99/0 in the deck, Innovus writes DIEAREA on 235/0
#          (streamOut_gpdk045_assura_lvs.map), so 99 -> 235 in the copy
#   out  : physical_design/v2_runs/<RUN_TAG>/pvs/fill/fill.gds
#          (fill shapes on datatype 1 of Metal1..Metal11)
#=============================================================================
PS1=x; source ~/.bashrc >/dev/null 2>&1
P=${PROJ_ROOT:-$HOME/projects/systolic_array_int8}
source $P/flow_config.sh >/dev/null 2>&1
: "${RUN_TAG:?RUN_TAG not set}"
D=$P/physical_design/v2_runs/$RUN_TAG
GDS=${GDS:-$D/results/sa_top_final.gds}
W=$D/pvs/fill; rm -rf $W; mkdir -p $W; cd $W || exit 1
# fill region (L-40): the GDS has no prBoundary geometry (99/0 -> 235/0 gave
# "LAYER prBoundary ... Total Original Geometry: 0", no fill), and the deck's
# alternative "create_polygon 0 0 X Y bulk;" fails ("Undefined layer 'bulk'",
# other argument orders: "CREATE_POLYGON: Invalid arguments"); "extent bulk;"
# (bounding box of the layout) works (pvs/filltry/t4)
# fill-to-fill clean-up (L-40): the deck fills each free region with its own
# rect_gen grid, and 4 Metal3 fill corners of neighbouring regions ended up
# 0.036 um apart (PVS METAL3.SP.1.1, min 0.07). rect_gen now writes a raw
# layer, fill shapes closer than the DRC minimum spacing to another fill shape
# (0.07 um on Metal1..9, 0.20 um on Metal10/11) are dropped, the rest output.
sed -e 's#^and prBoundary prBoundary L99999;#//&#' \
    -e 's#^not prBoundary L99999 bulk;#//&#' \
    -e 's#^//create_polygon 0 0 282.565 148.000  bulk;.*#extent bulk;#' \
    -e 's#^    puts "rule ${layer}_FILL { rect_gen -width ${w} -length ${l} -spacing ${f2f} -offset ${offset} -inside_of_layer _TMP${tmpcnt}; }"#    puts "rect_gen -width ${w} -length ${l} -spacing ${f2f} -offset ${offset} -inside_of_layer _TMP${tmpcnt} ${layer}_FRAWR;"\n    puts "exte ${layer}_FRAWR ${layer}_FRAWR -lt [expr {${f2f} < 0.2 ? 0.07 : 0.20}] -output region ${layer}_FV;"\n    puts "select -interact -not ${layer}_FRAWR ${layer}_FV ${layer}_FOK;"\n    puts "rule ${layer}_FILL { copy ${layer}_FOK; }"#' \
    $GPDK/pvs/pvlFILL.rul > pvlFILL.rul
grep -c '_FRAWR' pvlFILL.rul
grep -nE "prBoundary L99999|^extent|^results_db" pvlFILL.rul
t0=$(date +%s)
pvs -drc -dp 4 -top_cell sa_top -gds "$GDS" pvlFILL.rul </dev/null > pvs_fill.log 2>&1; rc=$?
echo "PVS_FILL rc=$rc $(( $(date +%s)-t0 )) s dir=$W"
ls -la $W/fill.gds 2>/dev/null
