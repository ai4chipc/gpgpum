// ----------------------------------------------------------------------------
// fakeram45_models.sv -- simulation-only stand-ins for the Nangate45 FakeRAM
// macros used by rtl/technology/asic/.
//
// The ORFS image ships liberty and LEF views of the FakeRAM macros but no
// Verilog model, so a simulation of the macro-mapped RTL has to supply one.
// This model is deliberately PESSIMISTIC rather than convenient: rd_out is
// driven with $random in every cycle that is not a read, that is while ce_in
// is low and during a write.  The shipped liberty does not specify what rd_out
// does in those cycles, so any RTL that relied on the macro holding its output
// would produce wrong results here and fail the benchmark comparison.
//
// This file is simulation only and is never part of the synthesis or physical
// design inputs.
// ----------------------------------------------------------------------------
module gpgpu_fakeram_1rw_model #(
  parameter int WIDTH = 32,
  parameter int DEPTH = 64
) (
  input  wire                     clk,
  input  wire                     ce_in,
  input  wire                     we_in,
  input  wire [$clog2(DEPTH)-1:0] addr_in,
  input  wire [WIDTH-1:0]         wd_in,
  input  wire [WIDTH-1:0]         w_mask_in,
  output reg  [WIDTH-1:0]         rd_out
);
  reg [WIDTH-1:0] mem [0:DEPTH-1];
  integer b;

  always @(posedge clk) begin
    if (ce_in && !we_in) rd_out <= mem[addr_in];
    else                 rd_out <= $random;
    if (ce_in && we_in) begin
      for (b = 0; b < WIDTH; b = b + 1)
        if (w_mask_in[b]) mem[addr_in][b] <= wd_in[b];
    end
  end
endmodule

module fakeram45_32x64 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [4:0]            addr_in,
  input  wire [63:0]           wd_in,
  input  wire [63:0]           w_mask_in,
  output wire [63:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(64), .DEPTH(32)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_1024x32 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [9:0]            addr_in,
  input  wire [31:0]           wd_in,
  input  wire [31:0]           w_mask_in,
  output wire [31:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(32), .DEPTH(1024)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_128x32 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [6:0]            addr_in,
  input  wire [31:0]           wd_in,
  input  wire [31:0]           w_mask_in,
  output wire [31:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(32), .DEPTH(128)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_128x256 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [6:0]            addr_in,
  input  wire [255:0]           wd_in,
  input  wire [255:0]           w_mask_in,
  output wire [255:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(256), .DEPTH(128)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_256x48 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [7:0]            addr_in,
  input  wire [47:0]           wd_in,
  input  wire [47:0]           w_mask_in,
  output wire [47:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(48), .DEPTH(256)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_256x96 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [7:0]            addr_in,
  input  wire [95:0]           wd_in,
  input  wire [95:0]           w_mask_in,
  output wire [95:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(96), .DEPTH(256)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule

module fakeram45_256x32 (
  input  wire                  clk,
  input  wire                  ce_in,
  input  wire                  we_in,
  input  wire [7:0]            addr_in,
  input  wire [31:0]           wd_in,
  input  wire [31:0]           w_mask_in,
  output wire [31:0]           rd_out
);
  gpgpu_fakeram_1rw_model #(.WIDTH(32), .DEPTH(256)) u_model (
    .clk(clk), .ce_in(ce_in), .we_in(we_in), .addr_in(addr_in),
    .wd_in(wd_in), .w_mask_in(w_mask_in), .rd_out(rd_out)
  );
endmodule
