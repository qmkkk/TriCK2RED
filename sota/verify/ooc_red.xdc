create_clock -name core_clk -period 4.000 [get_ports clk]
set_property HD.CLK_SRC BUFGCTRL_X0Y0 [get_ports clk]
# Characterize internal synchronous paths only. No board I/O timing or reset release.
set_false_path -from [get_ports {rst_n mode_sel[*] bypass_canon data_in[*]}]
set_false_path -to [get_ports {data_out[*]}]
