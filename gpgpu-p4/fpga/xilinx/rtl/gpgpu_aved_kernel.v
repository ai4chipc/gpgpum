// ----------------------------------------------------------------------------
// gpgpu_aved_kernel.v -- block-design wrapper of the GPU for the AVED shell.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// Vivado infers the AXI interfaces of a block-design module reference from the
// port names, and it refuses a SystemVerilog file as the top of a module
// reference (filemgmt 56-195).  This wrapper is therefore plain Verilog-2001;
// it instantiates the SystemVerilog gpgpu_fpga_top, which is allowed.
//
// It renames the ports to the S_AXI_* / M_AXI_* convention and fixes the
// device-memory backend to the AXI4 master, so the device memory is the board
// HBM instead of 11 MiB of on-chip URAM.  Nothing else changes: the register
// map, the DCR map and the three apertures are the ones of gpgpu_fpga_top.
//
// MEM_DATA_WIDTH and MEM_BEAT_BYTES are parameters rather than package
// imports because Verilog-2001 cannot import gpu_config_pkg.  aved_build.sh
// parses them out of the generated configuration package and passes them in,
// so the generated package stays the single source of truth.
// ----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module gpgpu_aved_kernel #(
  parameter integer AP0_BYTES      = 8388608,
  parameter integer AP1_BYTES      = 1048576,
  parameter integer AP2_BYTES      = 2097152,
  parameter integer AXI_ADDR_W     = 48,
  parameter integer AXI_ID_W       = 4,
  parameter integer MEM_DATA_WIDTH = 256,
  parameter integer MEM_BEAT_BYTES = 32,
  // The AVED NoC fixes the address of HBM0_PC0 on the PL side at 0x40_0000_0000,
  // so the GPU master cannot start its device memory at 0.  AXI_BASE is added to
  // the two address outputs; the GPU-side aperture arithmetic is untouched.
  parameter [AXI_ADDR_W-1:0] AXI_BASE = 48'h004000000000
) (
  // Vivado has to know which clock and reset the two inferred AXI interfaces
  // belong to.  Without the association it leaves their FREQ_HZ at the 100 MHz
  // default of an unknown RTL module, while the SmartConnect on the other side
  // derives the frequency of the clock net, and block-design validation fails
  // with BD 41-237.  With the association both sides derive the same value.
  (* ASSOCIATED_BUSIF  = "S_AXI:M_AXI" *)
  (* ASSOCIATED_RESET  = "ap_rst_n" *)
  input  wire                        ap_clk,
  input  wire                        ap_rst_n,

  // ---- AXI4-Lite slave: register block (0x000..0x08C) + host window ----
  input  wire [15:0]                 S_AXI_AWADDR,
  input  wire [2:0]                  S_AXI_AWPROT,
  input  wire                        S_AXI_AWVALID,
  output wire                        S_AXI_AWREADY,
  input  wire [31:0]                 S_AXI_WDATA,
  input  wire [3:0]                  S_AXI_WSTRB,
  input  wire                        S_AXI_WVALID,
  output wire                        S_AXI_WREADY,
  output wire [1:0]                  S_AXI_BRESP,
  output wire                        S_AXI_BVALID,
  input  wire                        S_AXI_BREADY,
  input  wire [15:0]                 S_AXI_ARADDR,
  input  wire [2:0]                  S_AXI_ARPROT,
  input  wire                        S_AXI_ARVALID,
  output wire                        S_AXI_ARREADY,
  output wire [31:0]                 S_AXI_RDATA,
  output wire [1:0]                  S_AXI_RRESP,
  output wire                        S_AXI_RVALID,
  input  wire                        S_AXI_RREADY,

  // ---- AXI4 master: device memory (HBM through the AVED NoC) ----
  output wire [AXI_ID_W-1:0]         M_AXI_AWID,
  output wire [AXI_ADDR_W-1:0]       M_AXI_AWADDR,
  output wire [7:0]                  M_AXI_AWLEN,
  output wire [2:0]                  M_AXI_AWSIZE,
  output wire [1:0]                  M_AXI_AWBURST,
  output wire                        M_AXI_AWVALID,
  input  wire                        M_AXI_AWREADY,
  output wire [MEM_DATA_WIDTH-1:0]   M_AXI_WDATA,
  output wire [MEM_BEAT_BYTES-1:0]   M_AXI_WSTRB,
  output wire                        M_AXI_WLAST,
  output wire                        M_AXI_WVALID,
  input  wire                        M_AXI_WREADY,
  input  wire [AXI_ID_W-1:0]         M_AXI_BID,
  input  wire [1:0]                  M_AXI_BRESP,
  input  wire                        M_AXI_BVALID,
  output wire                        M_AXI_BREADY,
  output wire [AXI_ID_W-1:0]         M_AXI_ARID,
  output wire [AXI_ADDR_W-1:0]       M_AXI_ARADDR,
  output wire [7:0]                  M_AXI_ARLEN,
  output wire [2:0]                  M_AXI_ARSIZE,
  output wire [1:0]                  M_AXI_ARBURST,
  output wire                        M_AXI_ARVALID,
  input  wire                        M_AXI_ARREADY,
  input  wire [AXI_ID_W-1:0]         M_AXI_RID,
  input  wire [MEM_DATA_WIDTH-1:0]   M_AXI_RDATA,
  input  wire [1:0]                  M_AXI_RRESP,
  input  wire                        M_AXI_RLAST,
  input  wire                        M_AXI_RVALID,
  output wire                        M_AXI_RREADY
);

  // mem_err_count is readable through the register block (MEM_ERR_CNT, 0x078),
  // so it does not need a port of its own.
  wire [31:0] mem_err_count;

  wire [AXI_ADDR_W-1:0] gpu_awaddr;
  wire [AXI_ADDR_W-1:0] gpu_araddr;

  assign M_AXI_AWADDR = gpu_awaddr + AXI_BASE;
  assign M_AXI_ARADDR = gpu_araddr + AXI_BASE;

  gpgpu_fpga_top #(
    .MEM_BACKEND_AXI (1'b1),
    .AP0_BYTES       (AP0_BYTES),
    .AP1_BYTES       (AP1_BYTES),
    .AP2_BYTES       (AP2_BYTES),
    .AXI_ADDR_W      (AXI_ADDR_W),
    .AXI_ID_W        (AXI_ID_W)
  ) u_gpu (
    .clk             (ap_clk),
    .rst_n           (ap_rst_n),

    .s_axi_awaddr    (S_AXI_AWADDR),
    .s_axi_awprot    (S_AXI_AWPROT),
    .s_axi_awvalid   (S_AXI_AWVALID),
    .s_axi_awready   (S_AXI_AWREADY),
    .s_axi_wdata     (S_AXI_WDATA),
    .s_axi_wstrb     (S_AXI_WSTRB),
    .s_axi_wvalid    (S_AXI_WVALID),
    .s_axi_wready    (S_AXI_WREADY),
    .s_axi_bresp     (S_AXI_BRESP),
    .s_axi_bvalid    (S_AXI_BVALID),
    .s_axi_bready    (S_AXI_BREADY),
    .s_axi_araddr    (S_AXI_ARADDR),
    .s_axi_arprot    (S_AXI_ARPROT),
    .s_axi_arvalid   (S_AXI_ARVALID),
    .s_axi_arready   (S_AXI_ARREADY),
    .s_axi_rdata     (S_AXI_RDATA),
    .s_axi_rresp     (S_AXI_RRESP),
    .s_axi_rvalid    (S_AXI_RVALID),
    .s_axi_rready    (S_AXI_RREADY),

    .m_axi_awid      (M_AXI_AWID),
    .m_axi_awaddr    (gpu_awaddr),
    .m_axi_awlen     (M_AXI_AWLEN),
    .m_axi_awsize    (M_AXI_AWSIZE),
    .m_axi_awburst   (M_AXI_AWBURST),
    .m_axi_awvalid   (M_AXI_AWVALID),
    .m_axi_awready   (M_AXI_AWREADY),
    .m_axi_wdata     (M_AXI_WDATA),
    .m_axi_wstrb     (M_AXI_WSTRB),
    .m_axi_wlast     (M_AXI_WLAST),
    .m_axi_wvalid    (M_AXI_WVALID),
    .m_axi_wready    (M_AXI_WREADY),
    .m_axi_bid       (M_AXI_BID),
    .m_axi_bresp     (M_AXI_BRESP),
    .m_axi_bvalid    (M_AXI_BVALID),
    .m_axi_bready    (M_AXI_BREADY),
    .m_axi_arid      (M_AXI_ARID),
    .m_axi_araddr    (gpu_araddr),
    .m_axi_arlen     (M_AXI_ARLEN),
    .m_axi_arsize    (M_AXI_ARSIZE),
    .m_axi_arburst   (M_AXI_ARBURST),
    .m_axi_arvalid   (M_AXI_ARVALID),
    .m_axi_arready   (M_AXI_ARREADY),
    .m_axi_rid       (M_AXI_RID),
    .m_axi_rdata     (M_AXI_RDATA),
    .m_axi_rresp     (M_AXI_RRESP),
    .m_axi_rlast     (M_AXI_RLAST),
    .m_axi_rvalid    (M_AXI_RVALID),
    .m_axi_rready    (M_AXI_RREADY),

    .mem_err_count   (mem_err_count)
  );

endmodule

`default_nettype wire