// ----------------------------------------------------------------------------
// gpu_sram_1rw.sv -- Nangate45 FakeRAM mapping of the 1RW SRAM wrapper.
//
// Selected with -DGPGPU_ASIC_MEM.  Without that define this file is empty and
// rtl/technology/generic/gpu_sram_1rw.sv provides the behavioural array, so the
// two flows elaborate the same RTL and only differ in the memory primitive.
//
// The shipped FakeRAM liberty does not state what rd_out does while ce_in is
// low, nor what it does during a write cycle: the memory_read() group carries
// only an address attribute and the rd_out timing arc is a plain rising_edge
// arc on clk.  The wrapper therefore keeps the last read result in a register
// of its own and forwards the macro output only in the cycle after a read.
// Nothing in the GPU depends on the macro holding its output.
//
// Geometries: the minimal configuration uses exactly two of them.  Any other
// geometry is a hard elaboration error rather than a silent fall back to
// flip-flops, which spec section 7 forbids.
// ----------------------------------------------------------------------------
`ifdef GPGPU_ASIC_MEM
module gpu_sram_1rw #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              en,
  input  logic              we,
  input  logic [ADDR_W-1:0] addr,
  input  logic [BE_W-1:0]   be,
  input  logic [DATA_W-1:0] wdata,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid
);

  // per-bit write mask from the byte enables
  function automatic logic [DATA_W-1:0] expand_be(input logic [BE_W-1:0] b);
    logic [DATA_W-1:0] m;
    m = '0;
    for (int i = 0; i < BE_W; i++) m[i*8 +: 8] = {8{b[i]}};
    return m;
  endfunction

  logic [DATA_W-1:0] wmask;
  assign wmask = expand_be(be);

  // ---- read data hold ----------------------------------------------------
  logic              rd_q;
  logic [DATA_W-1:0] macro_rdata;
  logic [DATA_W-1:0] hold_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_q   <= 1'b0;
      hold_q <= '0;
    end else begin
      rd_q <= en && !we;
      if (rd_q) hold_q <= macro_rdata;
    end
  end

  assign rdata  = rd_q ? macro_rdata : hold_q;
  assign rvalid = rd_q;

  generate
    if (DEPTH == 32 && DATA_W == 64) begin : g_32x64
      // one register file bank: NUM_WARPS * SLICES rows of one XLEN word
      fakeram45_32x64 u_sram (
        .clk       (clk),
        .ce_in     (en),
        .we_in     (we),
        .addr_in   (addr),
        .wd_in     (wdata),
        .w_mask_in (wmask),
        .rd_out    (macro_rdata)
      );
    end else if (DEPTH == 1024 && DATA_W == 64) begin : g_1024x64
      // one shared memory bank: two 1024x32 macros side by side
      for (genvar i = 0; i < 2; i++) begin : g_half
        fakeram45_1024x32 u_sram (
          .clk       (clk),
          .ce_in     (en),
          .we_in     (we),
          .addr_in   (addr),
          .wd_in     (wdata[i*32 +: 32]),
          .w_mask_in (wmask[i*32 +: 32]),
          .rd_out    (macro_rdata[i*32 +: 32])
        );
      end
    end else begin : g_unsupported
      $error("gpu_sram_1rw: no Nangate45 FakeRAM mapping for DEPTH=%0d DATA_W=%0d",
             DEPTH, DATA_W);
    end
  endgenerate

endmodule
`endif
