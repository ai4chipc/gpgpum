// -----------------------------------------------------------------------------
// smoke_core.sv
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// The bring-up core: AXI4-Lite register block + host stub + an inferred block
// RAM.  It has no board interface at all - the clock and the reset come from
// the platform (the Versal PS), which is exactly how the real GPU core will
// be attached to the AVED platform.
//
// On Versal a CIPS IP instance is mandatory for the PL to exist, so this
// module is used as a block design module reference (see
// fpga/xilinx/smoke/bd/smoke_bd.tcl).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module smoke_core (
    input  wire clk,
    input  wire rst_n
);

  localparam int unsigned ADDR_W = 12;
  localparam int unsigned DATA_W = 32;

  wire [ADDR_W-1:0]  awaddr;
  wire [ADDR_W-1:0]  araddr;
  wire [DATA_W-1:0]  wdata;
  wire [DATA_W-1:0]  rdata;
  wire [DATA_W/8-1:0] wstrb;
  wire                awvalid;
  wire                awready;
  wire                wvalid;
  wire                wready;
  wire                bvalid;
  wire [1:0]          bresp;
  wire                bready;
  wire                arvalid;
  wire                arready;
  wire                rvalid;
  wire [1:0]          rresp;
  wire                rready;

  (* keep_hierarchy = "yes" *) smoke_host_stub #(
      .ADDR_W(ADDR_W),
      .DATA_W(DATA_W)
  ) u_stub (
      .clk     (clk),
      .rst_n   (rst_n),
      .awaddr  (awaddr),
      .awvalid (awvalid),
      .awready (awready),
      .wdata   (wdata),
      .wstrb   (wstrb),
      .wvalid  (wvalid),
      .wready  (wready),
      .bvalid  (bvalid),
      .bresp   (bresp),
      .bready  (bready),
      .araddr  (araddr),
      .arvalid (arvalid),
      .arready (arready),
      .rdata   (rdata),
      .rresp   (rresp),
      .rvalid  (rvalid),
      .rready  (rready)
  );

  (* keep_hierarchy = "yes" *) smoke_axi_lite #(
      .ADDR_W(ADDR_W),
      .DATA_W(DATA_W)
  ) u_regs (
      .clk     (clk),
      .rst_n   (rst_n),
      .awaddr  (awaddr),
      .awvalid (awvalid),
      .awready (awready),
      .wdata   (wdata),
      .wstrb   (wstrb),
      .wvalid  (wvalid),
      .wready  (wready),
      .bvalid  (bvalid),
      .bresp   (bresp),
      .bready  (bready),
      .araddr  (araddr),
      .arvalid (arvalid),
      .arready (arready),
      .rdata   (rdata),
      .rresp   (rresp),
      .rvalid  (rvalid),
      .rready  (rready)
  );

  // --------------------------------------------------------------- memory --
  // A small inferred block RAM: proves that the project owned memory wrapper
  // style maps to a real RAM primitive on this device.
  localparam int unsigned MEM_DEPTH = 256;
  localparam int unsigned MEM_WIDTH = 32;
  localparam int unsigned MEM_AW     = $clog2(MEM_DEPTH);

  wire [MEM_AW-1:0]   mem_waddr;
  wire [MEM_AW-1:0]   mem_raddr;
  wire [MEM_WIDTH-1:0] mem_wdata;
  wire [MEM_WIDTH-1:0] mem_rdata;
  wire                 mem_we;
  wire                 mem_re;

  (* keep = "true" *) logic [15:0] mem_wr_ptr;
  (* keep = "true" *) logic [15:0] mem_rd_ptr;
  (* keep = "true" *) logic [31:0] mem_checksum;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      mem_wr_ptr   <= 16'd0;
      mem_rd_ptr   <= 16'd0;
      mem_checksum <= 32'd0;
    end else begin
      mem_wr_ptr   <= mem_wr_ptr + 16'd1;
      mem_rd_ptr   <= mem_rd_ptr + 16'd1;
      mem_checksum <= mem_checksum + mem_rdata;
    end
  end

  assign mem_waddr = mem_wr_ptr[MEM_AW-1:0];
  assign mem_raddr = mem_rd_ptr[MEM_AW-1:0];
  assign mem_wdata = {16'd0, mem_wr_ptr};
  assign mem_we    = 1'b1;
  assign mem_re    = 1'b1;

  (* keep_hierarchy = "yes" *) smoke_mem #(
      .DEPTH(MEM_DEPTH),
      .WIDTH(MEM_WIDTH)
  ) u_mem (
      .clk   (clk),
      .we    (mem_we),
      .waddr (mem_waddr),
      .wdata (mem_wdata),
      .re    (mem_re),
      .raddr (mem_raddr),
      .rdata (mem_rdata)
  );

endmodule

`default_nettype wire
