// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- one lane of the register file.
//
// The file is stored as two identical copies of a 2R1W array, one copy per
// pair of read ports (rs1/rs2 on copy A, rs3 and the spare port on copy B).
// Three operands can therefore always be read in a single cycle, including
// the case where all three register indices fall in the same bank -- which a
// parity-banked file with two read ports per bank cannot do. The price is one
// extra array per lane; see docs/microarchitecture.md for the trade-off and
// for the parity-banked variant we may select later.
module gpu_regfile_lane #(
  parameter int XLEN      = 64,
  parameter int NUM_WARPS = 4,
  parameter int SLICES    = 8,
  parameter int NUM_REGS  = 32,
  parameter bit IS_FP     = 1'b0,
  parameter int WARP_W    = (NUM_WARPS > 1) ? $clog2(NUM_WARPS) : 1,
  parameter int SLICE_W   = (SLICES > 1) ? $clog2(SLICES) : 1,
  parameter int DEPTH     = NUM_WARPS * NUM_REGS * SLICES,
  parameter int ADDR_W    = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
  input  logic                  clk,
  input  logic                  rst_n,

  input  logic [3:0]            rd_en,
  input  logic [4*WARP_W-1:0]   rd_warp,
  input  logic [4*SLICE_W-1:0]  rd_slice,
  input  logic [4*5-1:0]        rd_reg,
  output logic [4*XLEN-1:0]     rd_data,
  output logic [3:0]            rd_valid,

  input  logic                  w_en,
  input  logic [WARP_W-1:0]     w_warp,
  input  logic [SLICE_W-1:0]    w_slice,
  input  logic [4:0]            w_reg,
  input  logic [XLEN-1:0]       w_data
);

  function automatic logic [ADDR_W-1:0] mk_addr(
    input logic [WARP_W-1:0]  warp,
    input logic [SLICE_W-1:0] slice,
    input logic [4:0]         regidx
  );
    logic [ADDR_W-1:0] a;
    a = '0;
    a = a | ({{(ADDR_W-WARP_W){1'b0}}, warp} << (SLICE_W + 5));
    a = a | ({{(ADDR_W-SLICE_W){1'b0}}, slice} << 5);
    a = a | ({{(ADDR_W-5){1'b0}}, regidx});
    return a;
  endfunction

  logic [ADDR_W-1:0] raddr [0:3];
  logic [3:0]        rx0;

  always_comb begin
    for (int p = 0; p < 4; p++) begin
      logic [4:0] r;
      r = rd_reg[p*5 +: 5];
      raddr[p] = mk_addr(rd_warp[p*WARP_W +: WARP_W], rd_slice[p*SLICE_W +: SLICE_W], r);
      // Only force zero for an actual read of x0. When the port is idle the
      // request defaults to register 0, and masking on that would wipe the
      // read data the array is still holding while a functional unit stalls
      // the packet handshake.
      rx0[p]   = (!IS_FP) && rd_en[p] && (r == 5'd0);
    end
  end

  logic            w_is_x0;
  logic [ADDR_W-1:0] w_addr;
  assign w_is_x0 = (!IS_FP) && (w_reg == 5'd0);
  assign w_addr  = mk_addr(w_warp, w_slice, w_reg);

  logic [XLEN-1:0] a_rdata0, a_rdata1, b_rdata0, b_rdata1;
  logic [3:0]      rvalid;

  gpu_sram_2r1w #(.DATA_W(XLEN), .DEPTH(DEPTH)) u_copy_a (
    .clk(clk), .rst_n(rst_n),
    .ren0(rd_en[0]), .raddr0(raddr[0]), .rdata0(a_rdata0), .rvalid0(rvalid[0]),
    .ren1(rd_en[1]), .raddr1(raddr[1]), .rdata1(a_rdata1), .rvalid1(rvalid[1]),
    .wen(w_en && !w_is_x0), .waddr(w_addr),
    .wbe({XLEN/8{1'b1}}), .wdata(w_data)
  );

  gpu_sram_2r1w #(.DATA_W(XLEN), .DEPTH(DEPTH)) u_copy_b (
    .clk(clk), .rst_n(rst_n),
    .ren0(rd_en[2]), .raddr0(raddr[2]), .rdata0(b_rdata0), .rvalid0(rvalid[2]),
    .ren1(rd_en[3]), .raddr1(raddr[3]), .rdata1(b_rdata1), .rvalid1(rvalid[3]),
    .wen(w_en && !w_is_x0), .waddr(w_addr),
    .wbe({XLEN/8{1'b1}}), .wdata(w_data)
  );

  logic [3:0] rx0_q, ren_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rx0_q <= '0;
      ren_q <= '0;
    end else begin
      rx0_q <= rx0;
      ren_q <= rd_en;
    end
  end

  always_comb begin
    rd_data[0*XLEN +: XLEN] = rx0_q[0] ? '0 : a_rdata0;
    rd_data[1*XLEN +: XLEN] = rx0_q[1] ? '0 : a_rdata1;
    rd_data[2*XLEN +: XLEN] = rx0_q[2] ? '0 : b_rdata0;
    rd_data[3*XLEN +: XLEN] = rx0_q[3] ? '0 : b_rdata1;
    rd_valid = ren_q;
  end

endmodule
