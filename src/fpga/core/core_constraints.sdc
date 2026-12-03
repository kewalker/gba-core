#
# user core constraints
#
# put your clock groups in here as well as any net assignments
#

set_clock_groups -asynchronous \
 -group { bridge_spiclk } \
 -group { clk_74a } \
 -group { clk_74b } \
 -group { ic|mp1|mf_pllbase_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk ic|mp1|mf_pllbase_inst|altera_pll_i|general[2].gpll~PLL_OUTPUT_COUNTER|divclk } \
 -group { ic|mp1|mf_pllbase_inst|altera_pll_i|general[1].gpll~PLL_OUTPUT_COUNTER|divclk } \
 -group { ic|mp1|mf_pllbase_inst|altera_pll_i|general[3].gpll~PLL_OUTPUT_COUNTER|divclk } 
read_sdc core/sdram_constraints.sdc
read_sdc core/save_sram_constraints.sdc
# Raster and render clocks share one group only so the raster coordinate
# paths audited at 30 ns can be bounded; every other crossing is cut there.
read_sdc core/gamepak_render_target.sdc
# Memories register accesses settle for two CPU clocks (see the RTL).
read_sdc core/state_register_multicycle.sdc
