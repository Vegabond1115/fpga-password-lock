# CLOCK_50 on AF14. No generated clocks.
create_clock -name clk -period 20.000 [get_ports {clk}]
derive_clock_uncertainty

# Human inputs are asynchronous. Only paths launched by external pins
# are cut. The paths between synchronizer stages remain timed.
set_false_path -from [get_ports {rst_n enter_btn_n mode_btn_n sw_digit[*]}]
# Direct indicators have no external sampling clock.
set_false_path -to [get_ports {unlock hex0[*] hex1[*] hex2[*] hex3[*] hex4[*] hex5[*]}]
