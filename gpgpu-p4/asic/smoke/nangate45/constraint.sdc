# -----------------------------------------------------------------------------
# Nangate45 timing constraints for the ASIC flow smoke test.
#
# Units follow the Nangate45 liberty: time = 1 ns, capacitance = 1 fF.
# Covers the constraint set required by project spec section 16:
#   create_clock, input/output delay, clock uncertainty, clock transition,
#   maximum transition, maximum fanout, maximum capacitance.
# -----------------------------------------------------------------------------
current_design smoke_top

set clk_name   core_clock
set clk_port   clk
set clk_period 2.0
set clk_io_pct 0.20

# The clock period can be overridden from the environment so that the clock
# period sweep of project spec section 16 does not need an edited SDC file.
if { [info exists ::env(GPGPU_CLK_PERIOD)] } {
  set clk_period $::env(GPGPU_CLK_PERIOD)
}

create_clock -name $clk_name -period $clk_period [get_ports $clk_port]

# Virtual clock used to constrain the primary input / output paths.
create_clock -name vclk_$clk_name -period $clk_period

set_clock_latency 0.0 [get_clocks $clk_name]
set_clock_latency 0.0 [get_clocks vclk_$clk_name]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name [all_outputs]

# Setup / hold uncertainty (covers CTS skew + margin, kept identical pre- and
# post-CTS so that the reported numbers stay comparable).
set_clock_uncertainty -setup 0.05 [get_clocks $clk_name]
set_clock_uncertainty -hold  0.02 [get_clocks $clk_name]

# Clock transition assumed on the clock network.
set_clock_transition 0.10 [get_clocks $clk_name]

# Design-rule limits (OpenSTA).
set_max_transition  0.198535 [current_design]
set_max_capacitance 120.0    [current_design]
set_max_fanout      16       [current_design]
