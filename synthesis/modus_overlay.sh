#!/bin/bash
#=============================================================================
# modus_overlay.sh - build a private, repaired copy of the Modus 20.1 Tcl tree
#
# Why (docs/PNR_LOG_vi.md, L-03): the Modus 20.1 install on this server
# (/opt/eda/cadence/MODUS201, read-only squashfs) was hand-patched on
# 2026-11-28. No-op stubs were prepended to tb/tcl/framework/fwinit.tcl and
# fwTui.tcl, e.g.
#     namespace eval TCM { proc defineCmdArg {args} {} }
#     proc set_db {args} {}   proc get_db {args} { return "modus" } ...
# and the styluskit.modus.tcl line was commented out. The stub for
# TCM::defineCmdArg replaces the real C command, so every command loses its
# argument table -> "ERROR (TCM-96): Failed to parse arguments for command
# ... because arguments have not been defined".
#
# The install itself is never touched. This script copies tb/tcl (13 MB) to
# $MODUS_TCL_OVERLAY, removes the stubs and restores the styluskit line.
# run_atpg.sh points Modus at the copy with the documented Engineering Hot
# Fix variable QF_TCL_PATH. Cadence files -> keep the copy OUTSIDE the repo.
#=============================================================================
set -e
M=${MODUS_HOME:-/opt/eda/cadence/MODUS201}
SRC=$M/tools.lnx86/tb/tcl
O=${MODUS_TCL_OVERLAY:-$HOME/eda_overlay/modus201_tcl}

# the stubs are the lines before the first comment line (Cadence header)
nstub() { awk '/^#/{print NR-1; exit}' "$1"; }

[ "$(nstub $SRC/framework/fwinit.tcl)" = 24 ] && [ "$(nstub $SRC/framework/fwTui.tcl)" = 1 ] || {
    echo "ERROR: $SRC does not have the expected stub layout (24 + 1 lines)."
    echo "       The install changed - inspect it before building an overlay."
    exit 1
}

rm -rf "$O"; mkdir -p "$O"
cp -a "$SRC/." "$O/"
chmod -R u+w "$O"
sed -i '1,24d' "$O/framework/fwinit.tcl"
sed -i '1d'    "$O/framework/fwTui.tcl"
sed -i -E 's|^# #( +source \$env\(Install_Dir\)/../../etc/stylus/styluskit.modus.tcl)|\1|' \
    "$O/framework/fwinit.tcl"

[ "$(grep -c 'styluskit.modus.tcl' "$O/framework/fwinit.tcl")" = 2 ] &&
! grep -q '^# # .*styluskit' "$O/framework/fwinit.tcl" &&
! grep -qE '^namespace eval TCM \{ proc' "$O/framework/fwinit.tcl" "$O/framework/fwTui.tcl" || {
    echo "ERROR: overlay repair incomplete in $O"; exit 1; }
echo "Modus Tcl overlay ready: $O"
