// ----------------------------------------------------------------------------
// gpu_sram_1r1w.sv -- Nangate45 FakeRAM mapping of the 1R1W SRAM wrapper.
//
// Selected with -DGPGPU_ASIC_MEM; see gpu_sram_1rw.sv in this directory for
// why the read data needs an explicit hold register.
//
// The tag and data arrays of a cache never read and write in the same cycle:
// in gpu_cache_l1 and gpu_cache_l2 the read and write enables are assigned in
// one mutually exclusive if-else chain, so a single 1RW macro implements the
// 1R1W contract.  The macro is enabled for either access and its address is
// the write address while writing.  Read-during-write to the same address
// therefore never reaches the macro, which matters because a FakeRAM liberty
// does not say whether such a cycle returns the old word or the new one.
//
// Geometries: the minimal configuration uses the six below.  Any other
// geometry is a hard elaboration error rather than a silent fall back to
// flip-flops, which spec section 7 forbids.
// ----------------------------------------------------------------------------
`ifdef GPGPU_ASIC_MEM
module gpu_sram_1r1w #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 256,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              ren,
  input  logic [ADDR_W-1:0] raddr,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid,
  input  logic              wen,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [BE_W-1:0]   wbe,
  input  logic [DATA_W-1:0] wdata
);

  function automatic logic [DATA_W-1:0] expand_be(input logic [BE_W-1:0] b);
    logic [DATA_W-1:0] m;
    m = '0;
    for (int i = 0; i < BE_W; i++) m[i*8 +: 8] = {8{b[i]}};
    return m;
  endfunction

  logic [DATA_W-1:0] wmask;
  assign wmask = expand_be(wbe);

  // the single 1RW macro sees either access
  logic              ce, we;
  logic [ADDR_W-1:0] addr;
  assign ce   = ren | wen;
  assign we   = wen;
  assign addr = wen ? waddr : raddr;

  // ---- read data hold ----------------------------------------------------
  logic              rd_q;
  logic [DATA_W-1:0] macro_rdata;
  logic [DATA_W-1:0] hold_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_q   <= 1'b0;
      hold_q <= '0;
    end else begin
      rd_q <= ren;
      if (rd_q) hold_q <= macro_rdata;
    end
  end

  assign rdata  = rd_q ? macro_rdata : hold_q;
  assign rvalid = rd_q;

  generate
    if (DEPTH == 32 && DATA_W == 40) begin : g_32x40
      // L1 instruction cache tag array
      logic [63:0] wd_p, wm_p, rd_p;
      assign wd_p = {24'b0, wdata};
      assign wm_p = {24'b0, wmask};
      fakeram45_32x64 u_sram (
        .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
        .wd_in(wd_p), .w_mask_in(wm_p), .rd_out(rd_p)
      );
      assign macro_rdata = rd_p[39:0];
    end else if (DEPTH == 32 && DATA_W == 512) begin : g_32x512
      // L1 instruction cache data array
      logic [511:0] rd_p;
      for (genvar i = 0; i < 8; i++) begin : g_chunk
        fakeram45_32x64 u_sram (
          .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
          .wd_in(wdata[i*64 +: 64]), .w_mask_in(wmask[i*64 +: 64]),
          .rd_out(rd_p[i*64 +: 64])
        );
      end
      assign macro_rdata = rd_p;
    end else if (DEPTH == 128 && DATA_W == 40) begin : g_128x40
      // L1 data cache tag array
      logic [63:0] wd_p, wm_p, rd_p;
      assign wd_p = {24'b0, wdata};
      assign wm_p = {24'b0, wmask};
      for (genvar i = 0; i < 2; i++) begin : g_chunk
        fakeram45_128x32 u_sram (
          .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
          .wd_in(wd_p[i*32 +: 32]), .w_mask_in(wm_p[i*32 +: 32]),
          .rd_out(rd_p[i*32 +: 32])
        );
      end
      assign macro_rdata = rd_p[39:0];
    end else if (DEPTH == 128 && DATA_W == 512) begin : g_128x512
      // L1 data cache data array
      logic [511:0] rd_p;
      for (genvar i = 0; i < 2; i++) begin : g_chunk
        fakeram45_128x256 u_sram (
          .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
          .wd_in(wdata[i*256 +: 256]), .w_mask_in(wmask[i*256 +: 256]),
          .rd_out(rd_p[i*256 +: 256])
        );
      end
      assign macro_rdata = rd_p;
    end else if (DEPTH == 256 && DATA_W == 40) begin : g_256x40
      // L2 cache tag array
      logic [47:0] wd_p, wm_p, rd_p;
      assign wd_p = {8'b0, wdata};
      assign wm_p = {8'b0, wmask};
      fakeram45_256x48 u_sram (
        .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
        .wd_in(wd_p), .w_mask_in(wm_p), .rd_out(rd_p)
      );
      assign macro_rdata = rd_p[39:0];
    end else if (DEPTH == 256 && DATA_W == 512) begin : g_256x512
      // L2 cache data array: five 96 bit chunks plus one 32 bit chunk, which
      // is the cheapest cover of 512 bits the shipped flavours allow
      logic [511:0] rd_p;
      for (genvar i = 0; i < 6; i++) begin : g_chunk
        if (i < 5) begin : g_w96
          fakeram45_256x96 u_sram (
            .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
            .wd_in(wdata[i*96 +: 96]), .w_mask_in(wmask[i*96 +: 96]),
            .rd_out(rd_p[i*96 +: 96])
          );
        end else begin : g_w32
          fakeram45_256x32 u_sram (
            .clk(clk), .ce_in(ce), .we_in(we), .addr_in(addr),
            .wd_in(wdata[480 +: 32]), .w_mask_in(wmask[480 +: 32]),
            .rd_out(rd_p[480 +: 32])
          );
        end
      end
      assign macro_rdata = rd_p;
    end else begin : g_unsupported
      $error("gpu_sram_1r1w: no Nangate45 FakeRAM mapping for DEPTH=%0d DATA_W=%0d",
             DEPTH, DATA_W);
    end
  endgenerate

endmodule
`endif
