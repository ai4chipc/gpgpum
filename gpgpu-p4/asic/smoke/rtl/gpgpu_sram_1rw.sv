// -----------------------------------------------------------------------------
// gpgpu_sram_1rw.sv -- 1RW (single read/write port) SRAM wrapper.
//
// This is the reference wrapper shape for the GPU memory wrappers required by
// the project spec (section 7).  It is deliberately written so that the SAME
// RTL can be mapped either to
//
//   (a) a platform SRAM macro, when GPGPU_SRAM_MACRO is defined to the macro
//       module name (e.g. -DGPGPU_SRAM_MACRO=fakeram45_64x32).  The macro is
//       then treated as a black box by Yosys and linked against the platform
//       .lib / .lef by OpenROAD; or
//
//   (b) flip-flops, when GPGPU_SRAM_MACRO is not defined (small designs only;
//       the GPU must never use this path for real register files / shared
//       memory / caches).
//
// Port contract (kept identical for every flavour so that the GPU RTL does
// not have to change when the technology changes):
//   ce    : chip enable (cycle valid)
//   we    : write enable, only meaningful when ce is high
//   addr  : word address
//   wdata : write data
//   rdata : read data, registered on the rising clock edge when ce is high
//           (read-first / read-during-write returns the OLD word)
//
// GPGPU_SRAM_WRITE_MASK must be defined for macros that expose a per-bit
// write-mask input (w_mask_in); the mask is tied to all-ones.
// -----------------------------------------------------------------------------

module gpgpu_sram_1rw #(
  parameter int DEPTH = 64,
  parameter int WIDTH = 32
) (
  input  wire                     clk,
  input  wire                     ce,
  input  wire                     we,
  input  wire [$clog2(DEPTH)-1:0] addr,
  input  wire [WIDTH-1:0]         wdata,
  output wire [WIDTH-1:0]         rdata
);

`ifdef GPGPU_SRAM_MACRO
  `GPGPU_SRAM_MACRO u_sram (
    .clk      (clk),
    .ce_in    (ce),
    .we_in    (we),
    .addr_in  (addr),
    .wd_in    (wdata),
`ifdef GPGPU_SRAM_WRITE_MASK
    .w_mask_in({WIDTH{1'b1}}),
`endif
    .rd_out   (rdata)
  );
`else
  // Behavioural fallback: infers a memory that Yosys maps to flip-flops.
  reg [WIDTH-1:0] mem [0:DEPTH-1];
  reg [WIDTH-1:0] rdata_q;

  always @(posedge clk) begin
    if (ce) begin
      if (we) mem[addr] <= wdata;
      rdata_q <= mem[addr];
    end
  end

  assign rdata = rdata_q;
`endif

endmodule
