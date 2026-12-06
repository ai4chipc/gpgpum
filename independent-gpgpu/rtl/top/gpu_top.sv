// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- device top level for a single-core configuration.
//
// This revision exposes the instruction and data memory ports directly; the
// cache hierarchy and the multi-core interconnect are added in later phases.
// The ports use the unified beat protocol of gpu_pkg, so a testbench memory
// model, an FPGA DDR wrapper or a cache can be attached without changing the
// core.
module gpu_top
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,
  input  logic [CORE_W-1:0]             core_id,

  // device control registers and commands
  input  logic                          dcr_valid,
  output logic                          dcr_ready,
  input  logic [11:0]                   dcr_addr,
  input  logic [31:0]                   dcr_data,
  input  logic                          launch_valid,
  output logic                          launch_ready,
  output logic                          busy,
  output logic [31:0]                   cta_done_count,

  // instruction fetch port
  output mem_req_t                      ifetch_req,
  input  logic                          ifetch_req_ready,
  input  mem_rsp_t                      ifetch_rsp,
  output logic                          ifetch_rsp_ready,

  // data port
  output mem_req_t                      dmem_req,
  input  logic                          dmem_req_ready,
  input  mem_rsp_t                      dmem_rsp,
  output logic                          dmem_rsp_ready,

  // status
  output logic                          halted,
  output logic [31:0]                   err_code,
  output logic [31:0]                   err_pc,
  output logic [31:0]                   err_instr,
  output logic [63:0]                   mcycle,
  output logic [63:0]                   minstret
);

  cta_info_t                   cta;
  logic                        activate_valid, activate_ready;
  logic [WARP_W-1:0]           activate_warp;
  logic [31:0]                 activate_pc;
  logic [THREADS_PER_WARP-1:0] activate_mask;
  logic [WCTA_BITS-1:0]        activate_cta;
  logic [NUM_WARPS-1:0]        warp_active;
  logic                        core_idle;

  gpu_cmdproc u_cmd (
    .clk(clk), .rst_n(rst_n),
    .dcr_valid(dcr_valid), .dcr_ready(dcr_ready), .dcr_addr(dcr_addr), .dcr_data(dcr_data),
    .launch_valid(launch_valid), .launch_ready(launch_ready),
    .busy(busy), .cta_done_count(cta_done_count),
    .cta(cta),
    .activate_valid(activate_valid), .activate_ready(activate_ready),
    .activate_warp(activate_warp), .activate_pc(activate_pc),
    .activate_mask(activate_mask), .activate_cta(activate_cta),
    .warp_active(warp_active), .core_idle(core_idle)
  );

  gpu_core u_core (
    .clk(clk), .rst_n(rst_n),
    .core_id(core_id), .cta(cta),
    .activate_valid(activate_valid), .activate_ready(activate_ready),
    .activate_warp(activate_warp), .activate_pc(activate_pc),
    .activate_mask(activate_mask), .activate_cta(activate_cta),
    .warp_active(warp_active), .core_idle(core_idle),
    .ifetch_req(ifetch_req), .ifetch_req_ready(ifetch_req_ready),
    .ifetch_rsp(ifetch_rsp), .ifetch_rsp_ready(ifetch_rsp_ready),
    .dmem_req(dmem_req), .dmem_req_ready(dmem_req_ready),
    .dmem_rsp(dmem_rsp), .dmem_rsp_ready(dmem_rsp_ready),
    .halted(halted), .err_code(err_code), .err_pc(err_pc), .err_instr(err_instr),
    .mcycle(mcycle), .minstret(minstret)
  );

endmodule
