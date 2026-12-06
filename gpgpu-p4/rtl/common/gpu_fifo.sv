// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- synchronous FIFO with ready/valid ports.
//
// The output is registered, so there is no combinational path from the input
// side to the output side; this keeps the ready/valid chains short and makes
// the module safe to use as a pipeline stage boundary.
module gpu_fifo #(
  parameter int DATA_W = 32,
  parameter int DEPTH  = 4,
  parameter int PTR_W  = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int CNT_W  = $clog2(DEPTH + 1)
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              in_valid,
  output logic              in_ready,
  input  logic [DATA_W-1:0] in_data,
  output logic              out_valid,
  input  logic              out_ready,
  output logic [DATA_W-1:0] out_data,
  output logic [CNT_W-1:0]  count
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];
  logic [PTR_W-1:0]  wptr, rptr;
  logic [CNT_W-1:0]  cnt;

  assign count    = cnt;
  assign in_ready  = (cnt < CNT_W'(DEPTH));
  assign out_valid = (cnt != '0);
  assign out_data  = mem[rptr];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wptr <= '0;
      rptr <= '0;
      cnt  <= '0;
    end else begin
      if (in_valid && in_ready) begin
        wptr <= (wptr == PTR_W'(DEPTH-1)) ? '0 : wptr + 1'b1;
      end
      if (out_valid && out_ready) begin
        rptr <= (rptr == PTR_W'(DEPTH-1)) ? '0 : rptr + 1'b1;
      end
      case ({(in_valid && in_ready), (out_valid && out_ready)})
        2'b10:   cnt <= cnt + 1'b1;
        2'b01:   cnt <= cnt - 1'b1;
        default: cnt <= cnt;
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if (in_valid && in_ready) mem[wptr] <= in_data;
  end

endmodule
