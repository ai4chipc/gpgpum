// -----------------------------------------------------------------------------
// smoke_mem.sv
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// Proof that the project owned memory wrapper style (see
// fpga/xilinx/plan/memory_wrapper_plan.md) infers a real block RAM on Versal:
// synchronous read, one write port, no vendor primitive, no initial block.
// The array carries a `keep` attribute so that the optimiser cannot delete
// it (nothing in the bring-up design is observable off chip).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module smoke_mem #(
    parameter int unsigned DEPTH = 256,
    parameter int unsigned WIDTH = 32
) (
    input  wire                       clk,
    input  wire                       we,
    input  wire [$clog2(DEPTH)-1:0]  waddr,
    input  wire [WIDTH-1:0]           wdata,
    input  wire                       re,
    input  wire [$clog2(DEPTH)-1:0]  raddr,
    output wire [WIDTH-1:0]           rdata
);

  (* keep = "true" *) reg [WIDTH-1:0] mem [0:DEPTH-1];

  reg [WIDTH-1:0] rdata_r;

  always @(posedge clk) begin
    if (we) mem[waddr] <= wdata;
    if (re) rdata_r <= mem[raddr];
  end

  assign rdata = rdata_r;

endmodule

`default_nettype wire
