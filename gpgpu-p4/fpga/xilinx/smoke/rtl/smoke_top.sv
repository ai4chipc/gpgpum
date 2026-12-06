// -----------------------------------------------------------------------------
// smoke_top.sv -- optional PL-only wrapper around smoke_core.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// This wrapper shows how to clock smoke_core from a board differential clock
// (the Alveo V80 DDR4 system clock, CB15 / CB16, LVDS15, 200 MHz) with a
// local power-on reset, for devices where a board clock is preferred.
//
// NOTE: on Versal this variant cannot be placed on its own - the device needs
// a CIPS IP instance in the hierarchy (Vivado DRC CIPS-1, then
// "ERROR: [Place 30-494] The design is empty").  The default bring-up flow
// therefore uses the CIPS based block design (fpga/xilinx/smoke/bd/).
// This file is not part of the default configuration.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module smoke_top (
    input  wire sys_clk_p,
    input  wire sys_clk_n
);

  wire clk;

  IBUFDS #(
      .DIFF_TERM("TRUE"),
      .IOSTANDARD("LVDS15")
  ) u_ibufds (
      .I  (sys_clk_p),
      .IB (sys_clk_n),
      .O  (clk)
  );

  logic [15:0] por_cnt = 16'h0000;
  logic        rst_n;

  always_ff @(posedge clk) begin
    por_cnt <= por_cnt + 16'd1;
  end

  assign rst_n = &por_cnt;

  smoke_core u_core (
      .clk   (clk),
      .rst_n (rst_n)
  );

endmodule

`default_nettype wire
