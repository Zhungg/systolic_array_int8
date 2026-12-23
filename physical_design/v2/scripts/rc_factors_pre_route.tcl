# rc_factors_pre_route.tcl - pre-route RC scale factors for sa_top v2 (S5d)
# Source: report_rc_factors -pre_route true -reference high, written to
#   physical_design/v2_runs/p3p4_u60/reports/place/rc_factors.tcl by the first
#   04_place run (placed + eGR design, factors 1.0). Pre-route cap was ~14 %
#   below IQuantus (high), outside 0.9-1.1 (innovus-block ch09); user agreed
#   2026-12-24 to apply these before place_opt_design.
update_rc_corner -name RC_WORST_125 -pre_route_cap 1.140 -pre_route_res 1.016
update_rc_corner -name RC_WORST_0   -pre_route_cap 1.140 -pre_route_res 1.021
update_rc_corner -name RC_BEST_125  -pre_route_cap 1.133 -pre_route_res 1.011
update_rc_corner -name RC_BEST_0    -pre_route_cap 1.133 -pre_route_res 1.015
