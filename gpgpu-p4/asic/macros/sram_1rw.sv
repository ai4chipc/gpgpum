// -----------------------------------------------------------------------------
// gpgpu_sram_1rw.sv -- 1RW SRAM wrapper for the GPU memory hierarchy.
//
// This is the canonical wrapper shape required by project spec section 7.  The
// same RTL is used for the register file, the shared memory and the cache
// data arrays; only the geometry and the backing macro change.
//
// Port contract (identical for every technology so that the GPU RTL does not
// have to change when the technology changes):
//
//   clk    : single clock of the memory array
//   ce     : chip enable, the cycle carries a valid access
//   we     : write enable, only meaningful while ce is high
//   addr   : word address
//   wdata  : write data
//   rdata  : read data, registered on the rising clock edge while ce is high
//            (read-first: a write and a read to the same address in the same
//            cycle return the OLD word)
//   rvalid : the read data is valid one cycle after ce was asserted
//
// Mapping to a macro:
//
//   * GPGPU_SRAM_MACRO is set to the module name of the SRAM macro.  The
//     wrapper then instantiates that macro directly instead of describing the
//     array behaviourally, so that Yosys keeps the instance as a black box
//     and OpenROAD links it against the liberty and LEF views.
//   * GPGPU_SRAM_WRITE_MASK has to be defined for macros that expose a
//     per-bit write mask input.
//   * The macro geometry (DEPTH x WIDTH) has to match the parameters of the
//     wrapper, otherwise the address or data bus does not match the liberty
//     view and the link fails.
//
// The macro interface of FakeRAM 2.0 is:
//
//   clk, ce_in, we_in, addr_in[ADDR_W-1:0], wd_in[W-1:0], rd_out[W-1:0]
//   and, on some flavours, w_mask_in[W-1:0]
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
  output wire [WIDTH-1:0]         rdata,
  output wire                     rvalid
);

  assign rvalid = ce;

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
  // Behavioural fallback.  Yosys maps this to flip-flops, which is only
  // acceptable for small arrays; the register file, shared memory and caches
  // of the GPU must always use the macro path (spec section 7).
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
