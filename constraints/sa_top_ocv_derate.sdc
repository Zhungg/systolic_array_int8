#=============================================================================
# sa_top_ocv_derate.sdc - flat on-chip-variation derate (Innovus, MMMC=multi)
#
# gsclib045 has no AOCV/LVF tables, so OCV is modelled with a flat cell-delay
# derate on data AND clock paths: late (max) paths +5 %, early (min) paths -5 %.
# With timing_analysis_cppr both, the common clock path is credited back.
# Net delays are not derated (the rcworst/rcbest corners cover wire spread).
# Not read by Genus (synthesis is timed without OCV).
#=============================================================================
set_timing_derate -early 0.95 -cell_delay
set_timing_derate -late  1.05 -cell_delay
