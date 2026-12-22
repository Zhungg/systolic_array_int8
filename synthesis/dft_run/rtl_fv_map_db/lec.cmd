REAd IMplementation Information fv/sa_top -revised fv_map
SET PARAllel Option -threads 1,4 -norelease_license
SET COmpare Options -threads 1,4
SET UNDEfined Cell black_box -noascend -both
ADD SEarch Path /eda/PDK/gsclib045_all_v4.8/gsclib045/timing -library -both
REAd LIbrary -liberty -both /eda/PDK/gsclib045_all_v4.8/gsclib045/timing/slow_vdd1v0_basicCells.lib
SET UNDRiven Signal 0 -golden
SET NAming Style genus -golden
SET NAming Rule %s[%d] -instance_array -golden
SET NAming Rule %s_reg -register -golden
SET NAming Rule %L.%s %L[%d].%s %s -instance -golden
SET NAming Rule %L.%s %L[%d].%s %s -variable -golden
SET NAming Rule -ungroup_separator _ -golden
SET HDl Options -const_port_extend
SET HDl Options -VERILOG_INCLUDE_DIR sep:src:cwd
DELete SEarch Path -all -design -golden
ADD SEarch Path /home/icer/projects/sa_int8_45nm/rtl -design -golden
REAd DEsign -enumconstraint -define SYNTHESIS -merge bbox -golden -lastmod -noelab -sv09 /home/icer/projects/sa_int8_45nm/rtl/sa_pe.v\
   /home/icer/projects/sa_int8_45nm/rtl/sa_array.v /home/icer/projects/sa_int8_45nm/rtl/sa_top.v
ELAborate DEsign -golden -root sa_top -rootonly -rootonly
REAd DEsign -verilog95 -revised -lastmod -noelab fv/sa_top/fv_map.v.gz
ELAborate DEsign -revised -root sa_top
UNIQuify -all -nolib -golden
REPort DEsign Data
REPort BLack Box
SET FLatten Model -seq_constant
SET FLatten Model -seq_constant_x_to 0
SET FLatten Model -nodff_to_dlat_zero
SET FLatten Model -nodff_to_dlat_feedback
SET FLatten Model -hier_seq_merge
SET FLatten Model -balanced_modeling
ADD PIn Constraints 0 SE -revised
SET ANalyze Option -auto -report_map
WRIte HIer_compare Dofile hier_tmp1.lec.do -verbose -noexact_pin_match -constraint -usage -replace -balanced_extraction\
   -input_output_pin_equivalence -prepend_string "report_design_data; report_unmapped_points -summary; report_unmapped_points -notmapped; analyze_datapath -module -verbose; eval analyze_datapath -flowgraph -verbose"
RUN HIer_compare hier_tmp1.lec.do -dynamic_hierarchy
REPort HIer_compare Result -dynamicflattened
REPort VErification -hier -verbose
WRIte VErification Information
REPort VErification Information
REPort IMplementation Information
SET SYstem Mode lec
ANAlyze RESults -logfiles fv/sa_top/rtl_to_fv_map.log
EXIt -f
