// ----------------------------------------------------------------------------
// gpgpu_fpga_top.sv -- FPGA top level of the GPU.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
//   host AXI4-Lite  ->  gpgpu_fpga_csr  ->  DCR / launch / PMU  ->  gpu_top
//   gpu_top ifetch + dmem  ->  gpu_mem_arbiter  ->  device memory backend
//
// The device memory backend is selected by MEM_BACKEND_AXI:
//
//   0  gpgpu_devmem     on-chip URAM, self contained, no board resource
//   1  gpgpu_mem_to_axi4 AXI4 master, for the board DDR through the platform NoC
//
// Both backends implement the same GPU-side beat protocol and the same two
// apertures, so the rest of the design and the host software are identical.
//
// The instruction and the data port of gpu_top are merged by the project's own
// gpu_mem_arbiter (N = 2).  The arbiter routes responses back by request order,
// which is exactly what both backends provide because each keeps a single
// request in flight.
// ----------------------------------------------------------------------------
module gpgpu_fpga_top
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter bit MEM_BACKEND_AXI = 1'b0,
  parameter int AP0_BYTES  = 8388608,
  parameter int AP1_BYTES  = 1048576,
  parameter int AP2_BYTES  = 2097152,
  parameter int AXI_ADDR_W = 48,
  parameter int AXI_ID_W   = 4
) (
  input  logic        clk,
  input  logic        rst_n,

  // ---- host AXI4-Lite slave ----
  input  logic [15:0] s_axi_awaddr,
  input  logic [2:0]  s_axi_awprot,
  input  logic        s_axi_awvalid,
  output logic        s_axi_awready,
  input  logic [31:0] s_axi_wdata,
  input  logic [3:0]  s_axi_wstrb,
  input  logic        s_axi_wvalid,
  output logic        s_axi_wready,
  output logic [1:0]  s_axi_bresp,
  output logic        s_axi_bvalid,
  input  logic        s_axi_bready,
  input  logic [15:0] s_axi_araddr,
  input  logic [2:0]  s_axi_arprot,
  input  logic        s_axi_arvalid,
  output logic        s_axi_arready,
  output logic [31:0] s_axi_rdata,
  output logic [1:0]  s_axi_rresp,
  output logic        s_axi_rvalid,
  input  logic        s_axi_rready,

  // ---- device memory AXI4 master (driven only when MEM_BACKEND_AXI = 1) ----
  output logic [AXI_ID_W-1:0]       m_axi_awid,
  output logic [AXI_ADDR_W-1:0]     m_axi_awaddr,
  output logic [7:0]                m_axi_awlen,
  output logic [2:0]                m_axi_awsize,
  output logic [1:0]                m_axi_awburst,
  output logic                      m_axi_awvalid,
  input  logic                      m_axi_awready,
  output logic [MEM_DATA_WIDTH-1:0] m_axi_wdata,
  output logic [MEM_BEAT_BYTES-1:0] m_axi_wstrb,
  output logic                      m_axi_wlast,
  output logic                      m_axi_wvalid,
  input  logic                      m_axi_wready,
  input  logic [AXI_ID_W-1:0]       m_axi_bid,
  input  logic [1:0]                m_axi_bresp,
  input  logic                      m_axi_bvalid,
  output logic                      m_axi_bready,
  output logic [AXI_ID_W-1:0]       m_axi_arid,
  output logic [AXI_ADDR_W-1:0]     m_axi_araddr,
  output logic [7:0]                m_axi_arlen,
  output logic [2:0]                m_axi_arsize,
  output logic [1:0]                m_axi_arburst,
  output logic                      m_axi_arvalid,
  input  logic                      m_axi_arready,
  input  logic [AXI_ID_W-1:0]       m_axi_rid,
  input  logic [MEM_DATA_WIDTH-1:0] m_axi_rdata,
  input  logic [1:0]                m_axi_rresp,
  input  logic                      m_axi_rlast,
  input  logic                      m_axi_rvalid,
  output logic                      m_axi_rready,

  output logic [31:0] mem_err_count
);

  // -------------------------------------------------------------------------
  // command and status
  // -------------------------------------------------------------------------
  logic        gpu_rst_n;
  logic        dcr_valid, dcr_ready;
  logic [11:0] dcr_addr;
  logic [31:0] dcr_data;
  logic        launch_valid, launch_ready;
  logic [3:0]  pmu_sel;
  logic        pmu_clear;
  logic [31:0] pmu_data;
  logic        busy, halted;
  logic [31:0] cta_done_count, err_code, err_instr;
  logic [XLEN-1:0] err_pc;
  logic [63:0] mcycle, minstret;
  logic [63:0] ap0_base, ap1_base, ap2_base, win_base;
  logic        host_win_busy;

  // host port of the device memory (on-chip backend only)
  logic        h_req_valid, h_req_ready, h_req_write;
  logic [31:0] h_req_off, h_req_wdata, h_rsp_rdata;
  logic [3:0]  h_req_wstrb;
  logic        h_rsp_valid, h_rsp_ready;

  gpgpu_fpga_csr #(
    .AP0_BYTES  (AP0_BYTES),
    .AP1_BYTES  (AP1_BYTES),
    .AP2_BYTES  (AP2_BYTES),
    .PMU_EVENTS (16)
  ) u_csr (
    .clk(clk), .rst_n(rst_n),
    .s_axi_awaddr(s_axi_awaddr),   .s_axi_awprot(s_axi_awprot),
    .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata),     .s_axi_wstrb(s_axi_wstrb),
    .s_axi_wvalid(s_axi_wvalid),   .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp),     .s_axi_bvalid(s_axi_bvalid),
    .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr),   .s_axi_arprot(s_axi_arprot),
    .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata),     .s_axi_rresp(s_axi_rresp),
    .s_axi_rvalid(s_axi_rvalid),   .s_axi_rready(s_axi_rready),
    .dcr_valid(dcr_valid), .dcr_ready(dcr_ready),
    .dcr_addr(dcr_addr),   .dcr_data(dcr_data),
    .launch_valid(launch_valid), .launch_ready(launch_ready),
    .pmu_sel(pmu_sel), .pmu_clear(pmu_clear), .pmu_data(pmu_data),
    .busy(busy), .halted(halted), .cta_done_count(cta_done_count),
    .err_code(err_code), .err_pc(err_pc), .err_instr(err_instr),
    .mcycle(mcycle), .minstret(minstret),
    .ap0_base(ap0_base), .ap1_base(ap1_base), .ap2_base(ap2_base), .win_base(win_base),
    .h_req_valid(h_req_valid), .h_req_ready(h_req_ready),
    .h_req_write(h_req_write), .h_req_off(h_req_off),
    .h_req_wdata(h_req_wdata), .h_req_wstrb(h_req_wstrb),
    .h_rsp_valid(h_rsp_valid), .h_rsp_ready(h_rsp_ready),
    .h_rsp_rdata(h_rsp_rdata),
    .mem_err_count(mem_err_count),
    .gpu_rst_n(gpu_rst_n), .host_win_busy(host_win_busy)
  );

  // -------------------------------------------------------------------------
  // GPU
  // -------------------------------------------------------------------------
  mem_req_t ifetch_req, dmem_req;
  logic     ifetch_req_ready, dmem_req_ready;
  mem_rsp_t ifetch_rsp, dmem_rsp;
  logic     ifetch_rsp_ready, dmem_rsp_ready;

  gpu_top u_gpu (
    .clk(clk), .rst_n(gpu_rst_n), .core_id('0),
    .dcr_valid(dcr_valid), .dcr_ready(dcr_ready),
    .dcr_addr(dcr_addr),   .dcr_data(dcr_data),
    .launch_valid(launch_valid), .launch_ready(launch_ready),
    .busy(busy), .cta_done_count(cta_done_count),
    .ifetch_req(ifetch_req), .ifetch_req_ready(ifetch_req_ready),
    .ifetch_rsp(ifetch_rsp), .ifetch_rsp_ready(ifetch_rsp_ready),
    .dmem_req(dmem_req), .dmem_req_ready(dmem_req_ready),
    .dmem_rsp(dmem_rsp), .dmem_rsp_ready(dmem_rsp_ready),
    .halted(halted), .err_code(err_code), .err_pc(err_pc), .err_instr(err_instr),
    .mcycle(mcycle), .minstret(minstret),
    .pmu_sel(pmu_sel), .pmu_clear(pmu_clear), .pmu_data(pmu_data)
  );

  // -------------------------------------------------------------------------
  // port arbitration
  // -------------------------------------------------------------------------
  logic [1:0]            s_req_valid, s_req_ready, s_rsp_ready, s_rsp_valid;
  logic [2*MEMREQ_W-1:0] s_req_data;
  logic [2*MEMRSP_W-1:0] s_rsp_data;
  mem_req_t              m_req;
  logic                  m_req_ready;
  mem_rsp_t              m_rsp;
  logic                  m_rsp_ready;

  assign s_req_valid      = {dmem_req.valid, ifetch_req.valid};
  assign s_req_data       = {dmem_req, ifetch_req};
  assign ifetch_req_ready = s_req_ready[0];
  assign dmem_req_ready   = s_req_ready[1];
  assign ifetch_rsp       = mem_rsp_t'(s_rsp_data[0 +: MEMRSP_W]);
  assign dmem_rsp         = mem_rsp_t'(s_rsp_data[MEMRSP_W +: MEMRSP_W]);
  assign s_rsp_ready      = {dmem_rsp_ready, ifetch_rsp_ready};

  gpu_mem_arbiter #(.N(2)) u_arb (
    .clk(clk), .rst_n(gpu_rst_n),
    .s_req_valid(s_req_valid), .s_req_ready(s_req_ready), .s_req_data(s_req_data),
    .s_rsp_valid(s_rsp_valid), .s_rsp_ready(s_rsp_ready), .s_rsp_data(s_rsp_data),
    .m_req(m_req), .m_req_ready(m_req_ready),
    .m_rsp(m_rsp), .m_rsp_ready(m_rsp_ready)
  );

  // -------------------------------------------------------------------------
  // device memory backend
  // -------------------------------------------------------------------------
  if (MEM_BACKEND_AXI) begin : g_axi
    gpgpu_mem_to_axi4 #(
      .AXI_ADDR_W (AXI_ADDR_W),
      .AXI_ID_W   (AXI_ID_W),
      .AP0_BYTES  (AP0_BYTES),
      .AP1_BYTES  (AP1_BYTES),
      .AP2_BYTES  (AP2_BYTES)
    ) u_backend (
      .clk(clk), .rst_n(gpu_rst_n),
      .g_req(m_req), .g_req_ready(m_req_ready),
      .g_rsp(m_rsp), .g_rsp_ready(m_rsp_ready),
      .m_axi_awid(m_axi_awid),       .m_axi_awaddr(m_axi_awaddr),
      .m_axi_awlen(m_axi_awlen),     .m_axi_awsize(m_axi_awsize),
      .m_axi_awburst(m_axi_awburst), .m_axi_awvalid(m_axi_awvalid),
      .m_axi_awready(m_axi_awready),
      .m_axi_wdata(m_axi_wdata),     .m_axi_wstrb(m_axi_wstrb),
      .m_axi_wlast(m_axi_wlast),     .m_axi_wvalid(m_axi_wvalid),
      .m_axi_wready(m_axi_wready),
      .m_axi_bid(m_axi_bid),         .m_axi_bresp(m_axi_bresp),
      .m_axi_bvalid(m_axi_bvalid),   .m_axi_bready(m_axi_bready),
      .m_axi_arid(m_axi_arid),       .m_axi_araddr(m_axi_araddr),
      .m_axi_arlen(m_axi_arlen),     .m_axi_arsize(m_axi_arsize),
      .m_axi_arburst(m_axi_arburst), .m_axi_arvalid(m_axi_arvalid),
      .m_axi_arready(m_axi_arready),
      .m_axi_rid(m_axi_rid),         .m_axi_rdata(m_axi_rdata),
      .m_axi_rresp(m_axi_rresp),     .m_axi_rlast(m_axi_rlast),
      .m_axi_rvalid(m_axi_rvalid),   .m_axi_rready(m_axi_rready),
      .ap0_base(ap0_base), .ap1_base(ap1_base), .ap2_base(ap2_base),
      .err_count(mem_err_count)
    );
    // the on-chip host port has no meaning here
    assign h_req_ready = 1'b0;
    assign h_rsp_valid = 1'b0;
    assign h_rsp_rdata = '0;
  end else begin : g_uram
    gpgpu_devmem #(
      .AP0_BYTES (AP0_BYTES),
      .AP1_BYTES (AP1_BYTES),
      .AP2_BYTES (AP2_BYTES)
    ) u_backend (
      .clk(clk), .rst_n(gpu_rst_n),
      .g_req(m_req), .g_req_ready(m_req_ready),
      .g_rsp(m_rsp), .g_rsp_ready(m_rsp_ready),
      .h_req_valid(h_req_valid), .h_req_ready(h_req_ready),
      .h_req_write(h_req_write), .h_req_off(h_req_off),
      .h_req_wdata(h_req_wdata), .h_req_wstrb(h_req_wstrb),
      .h_rsp_valid(h_rsp_valid), .h_rsp_ready(h_rsp_ready),
      .h_rsp_rdata(h_rsp_rdata),
      .ap0_base(ap0_base), .ap1_base(ap1_base), .ap2_base(ap2_base),
      .err_count(mem_err_count)
    );
    // the AXI4 master ports do not exist in this configuration
    assign m_axi_awid    = '0;
    assign m_axi_awaddr  = '0;
    assign m_axi_awlen   = '0;
    assign m_axi_awsize  = '0;
    assign m_axi_awburst = '0;
    assign m_axi_awvalid = 1'b0;
    assign m_axi_wdata   = '0;
    assign m_axi_wstrb   = '0;
    assign m_axi_wlast   = 1'b0;
    assign m_axi_wvalid  = 1'b0;
    assign m_axi_bready  = 1'b0;
    assign m_axi_arid    = '0;
    assign m_axi_araddr  = '0;
    assign m_axi_arlen   = '0;
    assign m_axi_arsize  = '0;
    assign m_axi_arburst = '0;
    assign m_axi_arvalid = 1'b0;
    assign m_axi_rready  = 1'b0;
  end

endmodule
