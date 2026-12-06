# -----------------------------------------------------------------------------
# Nangate45 timing constraint template for the GPU top level.
#
# Project spec section 16 requires create_clock, input/output delay, clock
# uncertainty, clock transition, maximum transition, maximum fanout and
# maximum capacitance.  All of them are set below.
#
# UNITS: the Nangate45 liberty uses time_unit = 1 ns and capacitive_load_unit
# = 1 fF, so every number in this file is in ns / fF.
#
# The clock period is taken from the GPGPU_CLK_PERIOD environment variable when
# it is set, so that a period sweep (spec section 16) does not need an edited
# SDC file.  The literal below is the default.
# -----------------------------------------------------------------------------
current_design $::env(DESIGN_NAME)

set clk_name   core_clock
set clk_port   clk
set clk_period 2.0

if { [info exists ::env(GPGPU_CLK_PERIOD)] } {
  set clk_period $::env(GPGPU_CLK_PERIOD)
}

# Fraction of the period used as primary input / output delay.
set clk_io_pct 0.20

# --- clocks ----------------------------------------------------------------
create_clock -name $clk_name -period $clk_period [get_ports $clk_port]

# Virtual clock used to constrain the primary input and output paths.
create_clock -name vclk_$clk_name -period $clk_period

set_clock_latency 0.0 [get_clocks $clk_name]
set_clock_latency 0.0 [get_clocks vclk_$clk_name]

# --- IO delays -------------------------------------------------------------
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name [all_outputs]

# --- uncertainty and transition --------------------------------------------
# Setup uncertainty covers CTS skew plus margin; hold uncertainty is smaller.
# The same values are used before and after CTS so that the reported numbers
# stay comparable between the two runs.
set_clock_uncertainty -setup 0.05 [get_clocks $clk_name]
set_clock_uncertainty -hold  0.02 [get_clocks $clk_name]

# Clock transition assumed on the clock network.
set_clock_transition 0.10 [get_clocks $clk_name]

# --- design rule limits ----------------------------------------------------
# Values are in the liberty units of the platform: ns and fF for Nangate45.
# 0.198535 ns is the default_max_transition of the Nangate45 library.
set_max_transition  0.198535 [current_design]
set_max_capacitance 120.0    [current_design]
set_max_fanout      16       [current_design]

# --- generated clocks ------------------------------------------------------
# Add a generated clock for every divided or gated clock of the GPU top, e.g.
#   create_generated_clock -name gpu_clk_div2 -source [get_ports clk] \
#     -divide_by 2 [get_pins u_div/Q]
# There is currently only one clock domain in the GPU RTL, so no generated
# clock is declared here.

# --- false and multicycle paths --------------------------------------------
# None are declared.  Every path in the current GPU RTL is a real path that
# has to meet the target, and relaxing it would hide a timing problem rather
# than solve one (spec section 16).  A path may only be excluded here with a
# written justification, for example a documented asynchronous reset or a
# handshake that is guaranteed to be static.
#   set_false_path -from [get_pins u_sync/RST]
#   set_multicycle_path 2 -setup -from [get_clocks core_clock] -to [get_clocks core_clock]
