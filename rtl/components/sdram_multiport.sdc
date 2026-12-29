# Only for sdram_multiport with fast_command=1. The commands and write data go from registers on CLK_SYSTEM to the
# output registers on CLK_SDRAM, but are only taken on every second edge, the one that is also an edge of
# CLK_SYSTEM. So there are two clocks of CLK_SDRAM for it, not one.
# Without this the design is still right, but the timing analysis asks for twice the speed that is needed.
#
# The from is all registers on CLK_SYSTEM. Set the clock's name to that of the project.
# toggle_reg to toggle_fast_reg and second_reg is not included: that has one clock.
# The registers are in sdram_pins, with the instance name pins in sdram_multiport.
# Not tried in Quartus yet: check in the timing analyzer that these paths are there and have two clocks.
set sdram_system_clock [get_clocks {*pll_acore_inst*counter[2].output_counter|divclk}]
foreach r {pin_reg* b_second_reg* dq_output_reg* dq_out_reg* dq_second_reg* dqm_reg* dqm_second_reg*} {
	set_multicycle_path -setup -end -from $sdram_system_clock -to [get_registers "*pins|$r"] 2
	set_multicycle_path -hold -end -from $sdram_system_clock -to [get_registers "*pins|$r"] 1
}
