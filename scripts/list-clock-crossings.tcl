# Write every register-to-register path between different clocks of a fitted
# project. Clocks only, as the APF constraints create them: no clock groups and
# no false paths, so crossings that the production constraints cut are visible.
# Run in the project directory: quartus_sta -t list-clock-crossings.tcl OUT
set out [lindex $argv 0]
project_open ap_core
create_timing_netlist
create_clock -name clk_74a -period 13.468 [get_ports clk_74a]
create_clock -name clk_74b -period 13.468 [get_ports clk_74b]
create_clock -name bridge_spiclk -period 13.468 [get_ports bridge_spiclk]
derive_pll_clocks
update_timing_netlist
set names {}
foreach_in_collection c [get_clocks] {lappend names [get_clock_info -name $c]}
set f [open $out w]
foreach from $names { foreach to $names {
    if {$from eq $to} continue
    foreach_in_collection p [get_timing_paths -from_clock [get_clocks $from] -to_clock [get_clocks $to] -setup -npaths 500000 -pairs_only] {
        puts $f "$from\t$to\t[get_path_info $p -num_logic_levels]\t[get_node_info -name [get_path_info $p -from]]\t[get_node_info -name [get_path_info $p -to]]"
    }
}}
puts $f "END"
close $f
project_close
