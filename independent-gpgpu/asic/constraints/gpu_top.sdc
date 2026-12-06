# -----------------------------------------------------------------------------
# GPU top level timing constraints -- technology independent skeleton.
#
# This file is the platform independent skeleton of the GPU timing
# constraints.  The platform specific copies live next to the flow templates:
#
#   asic/openroad/nangate45/constraint.sdc   (time unit = 1 ns)
#   asic/openroad/asap7/constraint.sdc       (time unit = 1 ps)
#
# Copy the one that matches the target process and adjust the values.
#
# Project spec section 16 requires create_clock, input/output delay, clock
# uncertainty, clock transition, maximum transition, maximum fanout and
# maximum capacitance, plus generated clocks and justified false or multicycle
# paths where they exist.
# -----------------------------------------------------------------------------
current_design $::env(DESIGN_NAME)

# --- clock -----------------------------------------------------------------
set clk_name   core_clock
set clk_port   clk
set clk_period 1.0

if { [info exists ::env(GPGPU_CLK_PERIOD)] } {
  set clk_period $::env(GPGPU_CLK_PERIOD)
}

create_clock -name $clk_name -period $clk_period [get_ports $clk_port]

# Virtual clock for the primary IO paths.
create_clock -name vclk_$clk_name -period $clk_period

set_clock_latency 0.0 [get_clocks $clk_name]
set_clock_latency 0.0 [get_clocks vclk_$clk_name]

# --- IO delays -------------------------------------------------------------
# The GPU is connected to an L2 cache and to a host interface.  Both are
# synchronous to the same clock, so the IO delays are expressed against the
# virtual clock.
set clk_io_pct 0.20
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name $non_clock_inputs
set_output_delay [expr $clk_period * $clk_io_pct] -clock vclk_$clk_name [all_outputs]

# --- uncertainty and transition --------------------------------------------
set_clock_uncertainty -setup 0.05 [get_clocks $clk_name]
set_clock_uncertainty -hold  0.02 [get_clocks $clk_name]
set_clock_transition 0.10 [get_clocks $clk_name]

# --- design rule limits ----------------------------------------------------
# Set these in the platform specific file, in the liberty units of that
# platform (ns / fF for Nangate45, ps / fF for ASAP7).
set_max_transition  0.198535 [current_design]
set_max_capacitance 120.0     [current_design]
set_max_fanout      16        [current_design]

# --- generated clocks ------------------------------------------------------
# Declare a generated clock for every divided or gated clock of the GPU top.
# The GPU RTL currently has a single clock domain, so there is nothing to
# declare yet.  When a clock divider is added, the generated clock has to be
# declared, and the CDC between the domains has to be verified (spec
# sections 14.3 and 16).

# --- false and multicycle paths --------------------------------------------
# None at the moment.  Every path of the current GPU RTL is a real path that
# has to meet the target.  A path may only be excluded with a written
# justification; relaxing a constraint to hide a timing problem is forbidden
# by spec section 16.

# --- reporting -------------------------------------------------------------
# The following numbers have to be reported for every run (spec section 16):
#   target clock period, critical path, WNS, TNS, setup violation count,
#   hold violation count, unconstrained endpoint count, achieved frequency.
# asic/openroad/report_timing.sh produces them from the routed database.
