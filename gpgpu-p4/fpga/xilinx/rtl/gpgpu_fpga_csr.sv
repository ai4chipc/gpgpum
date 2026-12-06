// ----------------------------------------------------------------------------
// gpgpu_fpga_csr.sv -- AXI4-Lite control / status register block.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// 32-bit data, 16-bit byte address.  0x0000..0x0FFF is the register file,
// 0x1000..0xFFFF is a 60 KiB window into the device memory (see the host
// documentation in fpga/xilinx/host/README.md for the full map).
//
// The block owns three things the host needs and the GPU does not:
//
//   * the DCR and launch channels, which are a valid/ready handshake on the
//     GPU side and a single register write on the host side.  The write
//     response is held back until the GPU has accepted the command, so a
//     host that writes DCR_DATA twice in a row cannot lose a command;
//   * the 64-bit counters, which are read as two 32-bit halves.  Reading the
//     low half latches the high half, so the pair is consistent even though
//     the counter keeps running;
//   * the soft reset of the GPU core, which is a level bit and is released
//     through a two flip-flop synchroniser so that the core never sees a
//     reset deassertion that is not synchronous to its clock.
// ----------------------------------------------------------------------------
module gpgpu_fpga_csr
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int AP0_BYTES = 8388608,
  parameter int AP1_BYTES = 1048576,
  parameter int AP2_BYTES = 2097152,
  parameter int PMU_EVENTS = 16
) (
  input  logic        clk,
  input  logic        rst_n,

  // ---- AXI4-Lite slave ----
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

  // ---- GPU command channel ----
  output logic        dcr_valid,
  input  logic        dcr_ready,
  output logic [11:0] dcr_addr,
  output logic [31:0] dcr_data,
  output logic        launch_valid,
  input  logic        launch_ready,
  output logic [3:0]  pmu_sel,
  output logic        pmu_clear,
  input  logic [31:0] pmu_data,

  // ---- GPU status ----
  input  logic        busy,
  input  logic        halted,
  input  logic [31:0] cta_done_count,
  input  logic [31:0] err_code,
  input  logic [XLEN-1:0] err_pc,
  input  logic [31:0] err_instr,
  input  logic [63:0] mcycle,
  input  logic [63:0] minstret,

  // ---- device memory apertures ----
  output logic [63:0] ap0_base,
  output logic [63:0] ap1_base,
  output logic [63:0] ap2_base,
  output logic [63:0] win_base,

  // ---- host port of the device memory ----
  output logic        h_req_valid,
  input  logic        h_req_ready,
  output logic        h_req_write,
  output logic [31:0] h_req_off,
  output logic [31:0] h_req_wdata,
  output logic [3:0]  h_req_wstrb,
  input  logic        h_rsp_valid,
  output logic        h_rsp_ready,
  input  logic [31:0] h_rsp_rdata,

  input  logic [31:0] mem_err_count,

  // ---- reset of the GPU core ----
  output logic        gpu_rst_n,
  output logic        host_win_busy
);

  // -------------------------------------------------------------------------
  // register offsets
  // -------------------------------------------------------------------------
  localparam logic [11:0] R_MAGIC       = 12'h000;
  localparam logic [11:0] R_VERSION     = 12'h004;
  localparam logic [11:0] R_CAPS0       = 12'h008;
  localparam logic [11:0] R_CAPS1       = 12'h00C;
  localparam logic [11:0] R_SCRATCH     = 12'h010;
  localparam logic [11:0] R_CTRL        = 12'h014;
  localparam logic [11:0] R_STATUS      = 12'h018;
  localparam logic [11:0] R_DCR_ADDR    = 12'h01C;
  localparam logic [11:0] R_DCR_DATA    = 12'h020;
  localparam logic [11:0] R_PMU_SEL     = 12'h024;
  localparam logic [11:0] R_PMU_DATA    = 12'h028;
  localparam logic [11:0] R_CTA_DONE    = 12'h02C;
  localparam logic [11:0] R_ERR_CODE    = 12'h030;
  localparam logic [11:0] R_ERR_PC_LO   = 12'h034;
  localparam logic [11:0] R_ERR_PC_HI   = 12'h038;
  localparam logic [11:0] R_ERR_INSTR   = 12'h03C;
  localparam logic [11:0] R_MCYCLE_LO   = 12'h040;
  localparam logic [11:0] R_MCYCLE_HI   = 12'h044;
  localparam logic [11:0] R_MINSTRET_LO = 12'h048;
  localparam logic [11:0] R_MINSTRET_HI = 12'h04C;
  localparam logic [11:0] R_AP0_BASE_LO = 12'h050;
  localparam logic [11:0] R_AP0_BASE_HI = 12'h054;
  localparam logic [11:0] R_AP0_BYTES_LO= 12'h058;
  localparam logic [11:0] R_AP0_BYTES_HI= 12'h05C;
  localparam logic [11:0] R_AP1_BASE_LO = 12'h060;
  localparam logic [11:0] R_AP1_BASE_HI = 12'h064;
  localparam logic [11:0] R_AP1_BYTES_LO= 12'h068;
  localparam logic [11:0] R_AP1_BYTES_HI= 12'h06C;
  localparam logic [11:0] R_WIN_BASE_LO = 12'h070;
  localparam logic [11:0] R_WIN_BASE_HI = 12'h074;
  localparam logic [11:0] R_MEM_ERR_CNT = 12'h078;
  localparam logic [11:0] R_AP2_BASE_LO = 12'h080;
  localparam logic [11:0] R_AP2_BASE_HI = 12'h084;
  localparam logic [11:0] R_AP2_BYTES_LO= 12'h088;
  localparam logic [11:0] R_AP2_BYTES_HI= 12'h08C;
  localparam logic [11:0] R_LAUNCH      = 12'h07C;

  localparam logic [15:0] WIN_OFFSET    = 16'h1000;

  // -------------------------------------------------------------------------
  // register state
  // -------------------------------------------------------------------------
  logic [31:0] scratch_q;
  logic        soft_rst_q;
  logic [31:0] dcr_addr_q;
  logic [31:0] dcr_data_q;
  logic        dcr_pend_q;
  logic        launch_pend_q;
  logic [3:0]  pmu_sel_q;
  logic        pmu_clear_q;
  logic [31:0] mcycle_hi_q, minstret_hi_q;
  logic [63:0] ap0_base_q, ap1_base_q, ap2_base_q, win_base_q;

  assign ap0_base = ap0_base_q;
  assign ap1_base = ap1_base_q;
  assign ap2_base = ap2_base_q;
  assign win_base = win_base_q;

  assign dcr_valid    = dcr_pend_q;
  assign dcr_addr     = dcr_addr_q[11:0];
  assign dcr_data     = dcr_data_q;
  assign launch_valid = launch_pend_q;
  assign pmu_sel      = pmu_sel_q;
  assign pmu_clear    = pmu_clear_q;

  // -------------------------------------------------------------------------
  // GPU reset: level bit, released through a two flip-flop synchroniser
  // -------------------------------------------------------------------------
  logic [1:0] rst_sync_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rst_sync_q <= 2'b00;
    else        rst_sync_q <= {rst_sync_q[0], ~soft_rst_q};
  end
  assign gpu_rst_n = rst_sync_q[1];

  // -------------------------------------------------------------------------
  // byte-strobe helper
  // -------------------------------------------------------------------------
  function automatic logic [31:0] apply_strb(
      input logic [31:0] oldv,
      input logic [31:0] newv,
      input logic [3:0]  strb);
    logic [31:0] r;
    r = oldv;
    for (int b = 0; b < 4; b++) begin
      if (strb[b]) r[b*8 +: 8] = newv[b*8 +: 8];
    end
    return r;
  endfunction

  // -------------------------------------------------------------------------
  // write channel
  // -------------------------------------------------------------------------
  typedef enum logic [1:0] {W_IDLE, W_WAIT, W_RESP} wst_t;
  wst_t wst_q;

  logic        aw_latched, w_latched;
  logic [15:0] aw_addr_q;
  logic [31:0] w_data_q;
  logic [3:0]  w_strb_q;
  logic        w_is_win;
  logic        w_wait_dcr, w_wait_launch, w_wait_mem;

  assign s_axi_awready = !aw_latched && (wst_q == W_IDLE);
  assign s_axi_wready  = !w_latched  && (wst_q == W_IDLE);
  assign s_axi_bresp   = 2'b00;
  assign s_axi_bvalid  = (wst_q == W_RESP);


  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wst_q        <= W_IDLE;
      aw_latched   <= 1'b0;
      w_latched    <= 1'b0;
      aw_addr_q    <= '0;
      w_data_q     <= '0;
      w_strb_q     <= '0;
      w_is_win     <= 1'b0;
      w_wait_dcr   <= 1'b0;
      w_wait_launch<= 1'b0;
      w_wait_mem   <= 1'b0;
      scratch_q    <= '0;
      soft_rst_q   <= 1'b0;
      dcr_addr_q   <= '0;
      dcr_data_q   <= '0;
      dcr_pend_q   <= 1'b0;
      launch_pend_q<= 1'b0;
      pmu_sel_q    <= '0;
      pmu_clear_q  <= 1'b0;
      ap0_base_q   <= 64'd0;
      // the toolchain links the kernel image and the TLS blocks at
      // 0x180000000 (scripts/gpgpu-cc: STARTUP_ADDR), not at 0x1800000000
      ap1_base_q   <= 64'h0000_0001_8000_0000;
      ap2_base_q   <= 64'h0000_0000_ffd8_0000;
      win_base_q   <= 64'd0;
    end else begin
      pmu_clear_q <= 1'b0;

      if (dcr_pend_q && dcr_ready)       dcr_pend_q    <= 1'b0;
      if (launch_pend_q && launch_ready) launch_pend_q <= 1'b0;

      if (s_axi_awvalid && s_axi_awready) begin
        aw_latched <= 1'b1;
        aw_addr_q  <= s_axi_awaddr;
      end
      if (s_axi_wvalid && s_axi_wready) begin
        w_latched <= 1'b1;
        w_data_q  <= s_axi_wdata;
        w_strb_q  <= s_axi_wstrb;
      end

      case (wst_q)
        W_IDLE: begin
          if (aw_latched && w_latched) begin
            aw_latched    <= 1'b0;
            w_latched     <= 1'b0;
            w_is_win      <= (aw_addr_q >= WIN_OFFSET);
            w_wait_dcr    <= 1'b0;
            w_wait_launch <= 1'b0;
            w_wait_mem    <= 1'b0;
            if (aw_addr_q >= WIN_OFFSET) begin
              w_wait_mem <= 1'b1;
            end else begin
              case (aw_addr_q[11:0])
                R_SCRATCH:      scratch_q  <= apply_strb(scratch_q, w_data_q, w_strb_q);
                R_CTRL: begin
                  soft_rst_q  <= w_data_q[0];
                  pmu_clear_q <= w_data_q[1];
                  if (w_data_q[2]) begin
                    launch_pend_q <= 1'b1;
                    w_wait_launch <= 1'b1;
                  end
                end
                R_DCR_ADDR:     dcr_addr_q <= apply_strb(dcr_addr_q, w_data_q, w_strb_q);
                R_DCR_DATA: begin
                  dcr_data_q  <= apply_strb(dcr_data_q, w_data_q, w_strb_q);
                  dcr_pend_q  <= 1'b1;
                  w_wait_dcr  <= 1'b1;
                end
                R_PMU_SEL:      pmu_sel_q  <= w_data_q[3:0];
                R_AP0_BASE_LO:  ap0_base_q[31:0]  <= apply_strb(ap0_base_q[31:0],  w_data_q, w_strb_q);
                R_AP0_BASE_HI:  ap0_base_q[63:32] <= apply_strb(ap0_base_q[63:32], w_data_q, w_strb_q);
                R_AP1_BASE_LO:  ap1_base_q[31:0]  <= apply_strb(ap1_base_q[31:0],  w_data_q, w_strb_q);
                R_AP1_BASE_HI:  ap1_base_q[63:32] <= apply_strb(ap1_base_q[63:32], w_data_q, w_strb_q);
                R_AP2_BASE_LO:  ap2_base_q[31:0]  <= apply_strb(ap2_base_q[31:0],  w_data_q, w_strb_q);
                R_AP2_BASE_HI:  ap2_base_q[63:32] <= apply_strb(ap2_base_q[63:32], w_data_q, w_strb_q);
                R_WIN_BASE_LO:  win_base_q[31:0]  <= apply_strb(win_base_q[31:0],  w_data_q, w_strb_q);
                R_WIN_BASE_HI:  win_base_q[63:32] <= apply_strb(win_base_q[63:32], w_data_q, w_strb_q);
                R_LAUNCH: begin
                  if (w_data_q[0]) begin
                    launch_pend_q <= 1'b1;
                    w_wait_launch <= 1'b1;
                  end
                end
                default: ;
              endcase
            end
            wst_q <= W_WAIT;
          end
        end

        W_WAIT: begin
          // the response is held back until the GPU has accepted the command
          // or the device memory has answered the window access
          if (!w_wait_dcr && !w_wait_launch && !w_wait_mem) begin
            wst_q <= W_RESP;
          end else if (w_wait_dcr && !dcr_pend_q) begin
            w_wait_dcr <= 1'b0;
          end else if (w_wait_launch && !launch_pend_q) begin
            w_wait_launch <= 1'b0;
          end else if (w_wait_mem && h_rsp_valid) begin
            w_wait_mem <= 1'b0;
          end
        end

        W_RESP: begin
          if (s_axi_bready) wst_q <= W_IDLE;
        end

        default: wst_q <= W_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // read channel
  // -------------------------------------------------------------------------
  typedef enum logic [1:0] {R_IDLE, R_WAIT, R_RESP} rst_t;
  rst_t rst_q;

  logic        ar_latched;
  logic [15:0] ar_addr_q;
  logic        r_is_win;
  logic        r_wait_mem;

  assign s_axi_arready = !ar_latched && (rst_q == R_IDLE);
  assign s_axi_rresp   = 2'b00;
  assign s_axi_rvalid  = (rst_q == R_RESP);

  // The device memory has a single host port, so the write and the read path
  // take turns.  Each path only issues its request while the other one is not
  // waiting for a response, which is enough to serialise them: whichever path
  // issues first keeps the port until its response arrives.
  logic w_req_valid, r_req_valid;
  assign w_req_valid = (wst_q == W_WAIT) && w_is_win  && w_wait_mem && !h_rsp_valid &&
                       !((rst_q == R_WAIT) && r_wait_mem);
  assign r_req_valid = (rst_q == R_WAIT) && r_is_win  && r_wait_mem && !h_rsp_valid &&
                       !((wst_q == W_WAIT) && w_wait_mem);

  always_comb begin
    h_req_valid = 1'b0;
    h_req_write = 1'b0;
    h_req_off   = '0;
    h_req_wdata = '0;
    h_req_wstrb = '0;
    if (w_req_valid) begin
      h_req_valid = 1'b1;
      h_req_write = 1'b1;
      h_req_off   = win_base_q[31:0] + {16'd0, aw_addr_q - WIN_OFFSET};
      h_req_wdata = w_data_q;
      h_req_wstrb = w_strb_q;
    end else if (r_req_valid) begin
      h_req_valid = 1'b1;
      h_req_write = 1'b0;
      h_req_off   = win_base_q[31:0] + {16'd0, ar_addr_q - WIN_OFFSET};
    end
  end

  assign h_rsp_ready = ((wst_q == W_WAIT) && w_wait_mem && h_rsp_valid) ||
                       ((rst_q == R_WAIT) && r_wait_mem && h_rsp_valid);

  assign host_win_busy = ((wst_q == W_WAIT) && w_wait_mem) ||
                         ((rst_q == R_WAIT) && r_wait_mem);

  logic [31:0] csr_rdata;
  always_comb begin
    csr_rdata = 32'd0;
    case (ar_addr_q[11:0])
      R_MAGIC:        csr_rdata = 32'h4750_5531;
      R_VERSION:      csr_rdata = 32'h0001_0000;
      R_CAPS0:        csr_rdata = {8'(NUM_LANES), 8'(THREADS_PER_WARP),
                                   8'(NUM_WARPS), 8'(NUM_CORES)};
      R_CAPS1:        csr_rdata = {16'd0, 8'(PMU_EVENTS), 8'(MEM_BEAT_BYTES)};
      R_SCRATCH:      csr_rdata = scratch_q;
      R_CTRL:         csr_rdata = {29'd0, 1'b0, 1'b0, soft_rst_q};
      R_STATUS:       csr_rdata = {26'd0, (mem_err_count != 32'd0), host_win_busy,
                                   launch_ready, dcr_ready, halted, busy};
      R_DCR_ADDR:     csr_rdata = dcr_addr_q;
      R_DCR_DATA:     csr_rdata = dcr_data_q;
      R_PMU_SEL:      csr_rdata = {28'd0, pmu_sel_q};
      R_PMU_DATA:     csr_rdata = pmu_data;
      R_CTA_DONE:     csr_rdata = cta_done_count;
      R_ERR_CODE:     csr_rdata = err_code;
      R_ERR_PC_LO:    csr_rdata = err_pc[31:0];
      R_ERR_PC_HI:    csr_rdata = err_pc[XLEN-1:32];
      R_ERR_INSTR:    csr_rdata = err_instr;
      R_MCYCLE_LO:    csr_rdata = mcycle[31:0];
      R_MCYCLE_HI:    csr_rdata = mcycle_hi_q;
      R_MINSTRET_LO:  csr_rdata = minstret[31:0];
      R_MINSTRET_HI:  csr_rdata = minstret_hi_q;
      R_AP0_BASE_LO:  csr_rdata = ap0_base_q[31:0];
      R_AP0_BASE_HI:  csr_rdata = ap0_base_q[63:32];
      R_AP0_BYTES_LO: csr_rdata = 32'(AP0_BYTES);
      R_AP0_BYTES_HI: csr_rdata = 32'd0;
      R_AP1_BASE_LO:  csr_rdata = ap1_base_q[31:0];
      R_AP1_BASE_HI:  csr_rdata = ap1_base_q[63:32];
      R_AP1_BYTES_LO: csr_rdata = 32'(AP1_BYTES);
      R_AP1_BYTES_HI: csr_rdata = 32'd0;
      R_AP2_BASE_LO:  csr_rdata = ap2_base_q[31:0];
      R_AP2_BASE_HI:  csr_rdata = ap2_base_q[63:32];
      R_AP2_BYTES_LO: csr_rdata = 32'(AP2_BYTES);
      R_AP2_BYTES_HI: csr_rdata = 32'd0;
      R_WIN_BASE_LO:  csr_rdata = win_base_q[31:0];
      R_WIN_BASE_HI:  csr_rdata = win_base_q[63:32];
      R_MEM_ERR_CNT:  csr_rdata = mem_err_count;
      default:        csr_rdata = 32'd0;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rst_q        <= R_IDLE;
      ar_latched   <= 1'b0;
      ar_addr_q    <= '0;
      r_is_win     <= 1'b0;
      r_wait_mem   <= 1'b0;
      s_axi_rdata  <= '0;
      mcycle_hi_q  <= '0;
      minstret_hi_q<= '0;
    end else begin
      if (s_axi_arvalid && s_axi_arready) begin
        ar_latched <= 1'b1;
        ar_addr_q  <= s_axi_araddr;
      end

      case (rst_q)
        R_IDLE: begin
          if (ar_latched) begin
            ar_latched <= 1'b0;
            r_is_win   <= (ar_addr_q >= WIN_OFFSET);
            r_wait_mem <= (ar_addr_q >= WIN_OFFSET);
            if (ar_addr_q < WIN_OFFSET) begin
              // latch the high half of the 64-bit counters with the low half
              if (ar_addr_q[11:0] == R_MCYCLE_LO)   mcycle_hi_q   <= mcycle[63:32];
              if (ar_addr_q[11:0] == R_MINSTRET_LO) minstret_hi_q <= minstret[63:32];
            end
            rst_q <= R_WAIT;
          end
        end

        R_WAIT: begin
          if (r_wait_mem) begin
            if (h_rsp_valid) begin
              s_axi_rdata <= h_rsp_rdata;
              r_wait_mem  <= 1'b0;
              rst_q       <= R_RESP;
            end
          end else begin
            s_axi_rdata <= csr_rdata;
            rst_q       <= R_RESP;
          end
        end

        R_RESP: begin
          if (s_axi_rready) rst_q <= R_IDLE;
        end

        default: rst_q <= R_IDLE;
      endcase
    end
  end

  // AXI4-Lite protection bits are not used by this block
  logic unused_prot;
  assign unused_prot = &{1'b0, s_axi_awprot, s_axi_arprot};

endmodule
