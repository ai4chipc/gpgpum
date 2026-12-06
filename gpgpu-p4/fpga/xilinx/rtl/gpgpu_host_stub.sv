// ----------------------------------------------------------------------------
// gpgpu_host_stub.sv -- bring-up host stand-in for the FPGA platform.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// A small AXI4-Lite master that plays the role the host driver plays on a real
// board: it walks a fixed command list, writes the device control registers,
// loads and reads back the device memory through the host window, launches a
// kernel and collects the status and the performance counters.
//
// Why it exists.  The bring-up configuration has no PCIe: the design is a
// Versal CIPS plus our GPU, and the V80 board part exposes no user LED.  With
// an unconnected AXI-Lite slave the optimiser is free to delete the whole
// register block, the device memory and the GPU, and the resource and timing
// reports would describe an empty design.  Driving the slave from a real
// master keeps the entire path alive and exercises it in hardware.
//
// It is NOT a substitute for the host driver and it is NOT a verification of
// the RTL: it can only run inside the device image it is built into, and
// nothing it produces can be read back without a host.  In the production
// configuration (AVED platform, PCIe) this module is not instantiated at all
// and the CSR is driven by the host driver instead.
//
// The command list is a function of the step index, so it synthesises to a
// small ROM with no initial block and no external file.
// ----------------------------------------------------------------------------
module gpgpu_host_stub (
  input  logic        clk,
  input  logic        rst_n,

  output logic [15:0] m_axi_awaddr,
  output logic [2:0]  m_axi_awprot,
  output logic        m_axi_awvalid,
  input  logic        m_axi_awready,
  output logic [31:0] m_axi_wdata,
  output logic [3:0]  m_axi_wstrb,
  output logic        m_axi_wvalid,
  input  logic        m_axi_wready,
  input  logic [1:0]  m_axi_bresp,
  input  logic        m_axi_bvalid,
  output logic        m_axi_bready,
  output logic [15:0] m_axi_araddr,
  output logic [2:0]  m_axi_arprot,
  output logic        m_axi_arvalid,
  input  logic        m_axi_arready,
  input  logic [31:0] m_axi_rdata,
  input  logic [1:0]  m_axi_rresp,
  input  logic        m_axi_rvalid,
  output logic        m_axi_rready,

  // observable state, kept so that it survives optimisation
  output logic [31:0] signature,
  output logic [31:0] mismatch,
  output logic        poll_timeout,
  output logic        done,
  output logic [31:0] last_rdata
);

  // register offsets, identical to gpgpu_fpga_csr.sv
  localparam logic [15:0] R_MAGIC        = 16'h0000;
  localparam logic [15:0] R_CAPS0        = 16'h0008;
  localparam logic [15:0] R_SCRATCH      = 16'h0010;
  localparam logic [15:0] R_STATUS       = 16'h0018;
  localparam logic [15:0] R_DCR_ADDR     = 16'h001C;
  localparam logic [15:0] R_DCR_DATA     = 16'h0020;
  localparam logic [15:0] R_PMU_SEL      = 16'h0024;
  localparam logic [15:0] R_PMU_DATA     = 16'h0028;
  localparam logic [15:0] R_ERR_CODE     = 16'h0030;
  localparam logic [15:0] R_ERR_INSTR    = 16'h003C;
  localparam logic [15:0] R_MCYCLE_LO    = 16'h0040;
  localparam logic [15:0] R_MCYCLE_HI    = 16'h0044;
  localparam logic [15:0] R_MINSTRET_LO  = 16'h0048;
  localparam logic [15:0] R_MINSTRET_HI  = 16'h004C;
  localparam logic [15:0] R_AP0_BYTES_LO = 16'h0058;
  localparam logic [15:0] R_AP1_BYTES_LO = 16'h0068;
  localparam logic [15:0] R_WIN_BASE_LO  = 16'h0070;
  localparam logic [15:0] R_WIN_BASE_HI  = 16'h0074;
  localparam logic [15:0] R_MEM_ERR_CNT  = 16'h0078;
  localparam logic [15:0] R_LAUNCH       = 16'h007C;
  localparam logic [15:0] WIN_BASE       = 16'h1000;

  // DCR offsets, identical to sim/verilator/tb/gpu_tb.sv
  localparam logic [15:0] D_STARTUP_LO   = 16'h0010;
  localparam logic [15:0] D_STARTUP_HI   = 16'h0011;
  localparam logic [15:0] D_ENTRY_LO     = 16'h0012;
  localparam logic [15:0] D_ENTRY_HI     = 16'h0013;
  localparam logic [15:0] D_ARG_LO       = 16'h0014;
  localparam logic [15:0] D_ARG_HI       = 16'h0015;
  localparam logic [15:0] D_BLOCK_X      = 16'h0016;
  localparam logic [15:0] D_BLOCK_Y      = 16'h0017;
  localparam logic [15:0] D_BLOCK_Z      = 16'h0018;
  localparam logic [15:0] D_GRID_X       = 16'h0019;
  localparam logic [15:0] D_GRID_Y       = 16'h001A;
  localparam logic [15:0] D_GRID_Z       = 16'h001B;
  localparam logic [15:0] D_LMEM         = 16'h001C;
  localparam logic [15:0] D_BLOCK_SIZE   = 16'h001D;
  localparam logic [15:0] D_ENTRY_WARPS  = 16'h0024;

  localparam int POLL_TIMEOUT = 1048576;

  // -------------------------------------------------------------------------
  // command list
  // -------------------------------------------------------------------------
  typedef enum logic [2:0] {C_WR, C_RD, C_DCR, C_POLL, C_END} c_op_e;

  typedef struct packed {
    c_op_e       op;
    logic [15:0] addr;
    logic [31:0] data;
    logic [31:0] mask;
  } cmd_t;

  localparam int N_STEPS = 43;

  function automatic cmd_t cmd(input int unsigned i);
    cmd_t c;
    c.op   = C_END;
    c.addr = '0;
    c.data = '0;
    c.mask = '0;
    case (i)
      // ---- identify the device ----
      0:  begin c.op = C_RD;  c.addr = R_MAGIC;        c.data = 32'h4750_5531; c.mask = 32'hFFFF_FFFF; end
      1:  begin c.op = C_RD;  c.addr = R_CAPS0;        end
      2:  begin c.op = C_RD;  c.addr = R_AP0_BYTES_LO; end
      3:  begin c.op = C_RD;  c.addr = R_AP1_BYTES_LO; end
      // ---- register block read / write ----
      4:  begin c.op = C_WR;  c.addr = R_SCRATCH;      c.data = 32'hA5A5_A5A5; end
      5:  begin c.op = C_RD;  c.addr = R_SCRATCH;      c.data = 32'hA5A5_A5A5; c.mask = 32'hFFFF_FFFF; end
      // ---- device memory through the host window ----
      6:  begin c.op = C_WR;  c.addr = R_WIN_BASE_LO;  c.data = 32'h0000_0000; end
      7:  begin c.op = C_WR;  c.addr = R_WIN_BASE_HI;  c.data = 32'h0000_0000; end
      8:  begin c.op = C_WR;  c.addr = WIN_BASE + 16'h0000; c.data = 32'hDEAD_BEEF; end
      9:  begin c.op = C_WR;  c.addr = WIN_BASE + 16'h0004; c.data = 32'h1234_5678; end
      10: begin c.op = C_WR;  c.addr = WIN_BASE + 16'h0008; c.data = 32'h0000_0013; end
      11: begin c.op = C_RD;  c.addr = WIN_BASE + 16'h0000; c.data = 32'hDEAD_BEEF; c.mask = 32'hFFFF_FFFF; end
      12: begin c.op = C_RD;  c.addr = WIN_BASE + 16'h0004; c.data = 32'h1234_5678; c.mask = 32'hFFFF_FFFF; end
      13: begin c.op = C_RD;  c.addr = WIN_BASE + 16'h0008; c.data = 32'h0000_0013; c.mask = 32'hFFFF_FFFF; end
      // ---- program the device control registers ----
      14: begin c.op = C_DCR; c.addr = D_STARTUP_LO;   c.data = 32'h0001_0000; end
      15: begin c.op = C_DCR; c.addr = D_STARTUP_HI;   c.data = 32'h0000_0000; end
      16: begin c.op = C_DCR; c.addr = D_ENTRY_LO;     c.data = 32'h0001_0000; end
      17: begin c.op = C_DCR; c.addr = D_ENTRY_HI;     c.data = 32'h0000_0000; end
      18: begin c.op = C_DCR; c.addr = D_ARG_LO;       c.data = 32'h0002_0000; end
      19: begin c.op = C_DCR; c.addr = D_ARG_HI;       c.data = 32'h0000_0000; end
      20: begin c.op = C_DCR; c.addr = D_BLOCK_X;      c.data = 32'd32; end
      21: begin c.op = C_DCR; c.addr = D_BLOCK_Y;      c.data = 32'd1; end
      22: begin c.op = C_DCR; c.addr = D_BLOCK_Z;      c.data = 32'd1; end
      23: begin c.op = C_DCR; c.addr = D_GRID_X;       c.data = 32'd1; end
      24: begin c.op = C_DCR; c.addr = D_GRID_Y;       c.data = 32'd1; end
      25: begin c.op = C_DCR; c.addr = D_GRID_Z;       c.data = 32'd1; end
      26: begin c.op = C_DCR; c.addr = D_LMEM;         c.data = 32'd0; end
      27: begin c.op = C_DCR; c.addr = D_BLOCK_SIZE;   c.data = 32'd0; end
      28: begin c.op = C_DCR; c.addr = D_ENTRY_WARPS;  c.data = 32'd0; end
      // ---- launch ----
      29: begin c.op = C_WR;  c.addr = R_LAUNCH;       c.data = 32'h0000_0001; end
      // the device memory is zero initialised, so the first instruction fetch
      // returns 0x00000000 and the core is expected to halt on it
      30: begin c.op = C_POLL; c.addr = R_STATUS;      c.data = 32'h0000_0002; c.mask = 32'h0000_0002; end
      // ---- collect the result ----
      31: begin c.op = C_RD;  c.addr = R_ERR_CODE;     end
      32: begin c.op = C_RD;  c.addr = R_ERR_INSTR;    end
      33: begin c.op = C_RD;  c.addr = R_MCYCLE_LO;    end
      34: begin c.op = C_RD;  c.addr = R_MCYCLE_HI;    end
      35: begin c.op = C_RD;  c.addr = R_MINSTRET_LO;  end
      36: begin c.op = C_RD;  c.addr = R_MINSTRET_HI;  end
      37: begin c.op = C_RD;  c.addr = R_MEM_ERR_CNT;  end
      38: begin c.op = C_WR;  c.addr = R_PMU_SEL;      c.data = 32'd0; end
      39: begin c.op = C_RD;  c.addr = R_PMU_DATA;     end
      40: begin c.op = C_WR;  c.addr = R_PMU_SEL;      c.data = 32'd13; end
      41: begin c.op = C_RD;  c.addr = R_PMU_DATA;     end
      default: begin c.op = C_END; end
    endcase
    return c;
  endfunction

  // -------------------------------------------------------------------------
  // sequencer
  // -------------------------------------------------------------------------
  int unsigned pc_q;
  logic        dcr_phase_q;
  cmd_t        c;
  assign c = cmd(pc_q);

  typedef enum logic [2:0] {
    SQ_FETCH, SQ_WR_WAIT, SQ_RD_WAIT, SQ_POLL_WAIT, SQ_NEXT, SQ_DONE
  } sq_t;
  sq_t sq_q;

  logic [31:0] poll_cnt_q;
  logic [31:0] rd_data_latched;

  // write and read engines take their address and data straight from the
  // current command, so there is no staging register to get out of step
  logic        wr_start, rd_start;
  logic        wr_done, rd_done;
  logic [15:0] wr_addr, rd_addr;
  logic [31:0] wr_data;

  assign wr_start = (sq_q == SQ_FETCH) && ((c.op == C_WR) || (c.op == C_DCR));
  assign rd_start = (sq_q == SQ_FETCH) && ((c.op == C_RD) || (c.op == C_POLL));

  always_comb begin
    if (c.op == C_DCR) begin
      wr_addr = dcr_phase_q ? R_DCR_DATA : R_DCR_ADDR;
      wr_data = dcr_phase_q ? c.data : {16'd0, c.addr};
    end else begin
      wr_addr = c.addr;
      wr_data = c.data;
    end
    rd_addr = c.addr;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pc_q          <= 0;
      dcr_phase_q   <= 1'b0;
      sq_q          <= SQ_FETCH;
      poll_cnt_q    <= '0;
      signature     <= 32'h0000_0000;
      mismatch      <= 32'd0;
      poll_timeout  <= 1'b0;
      done          <= 1'b0;
      last_rdata    <= 32'd0;
    end else begin
      case (sq_q)
        SQ_FETCH: begin
          case (c.op)
            C_END:  sq_q <= SQ_DONE;
            C_WR:   sq_q <= SQ_WR_WAIT;
            C_DCR:  sq_q <= SQ_WR_WAIT;
            C_RD:   sq_q <= SQ_RD_WAIT;
            C_POLL: sq_q <= SQ_POLL_WAIT;
            default: sq_q <= SQ_DONE;
          endcase
        end

        SQ_WR_WAIT: begin
          if (wr_done) begin
            if ((c.op == C_DCR) && !dcr_phase_q) begin
              dcr_phase_q <= 1'b1;
              sq_q        <= SQ_FETCH;
            end else begin
              dcr_phase_q <= 1'b0;
              sq_q        <= SQ_NEXT;
            end
          end
        end

        SQ_RD_WAIT: begin
          if (rd_done) begin
            last_rdata <= rd_data_latched;
            signature  <= {signature[30:0], signature[31]} ^ rd_data_latched;
            if ((rd_data_latched & c.mask) != (c.data & c.mask)) begin
              mismatch <= mismatch + 32'd1;
            end
            sq_q <= SQ_NEXT;
          end
        end

        SQ_POLL_WAIT: begin
          if (rd_done) begin
            last_rdata <= rd_data_latched;
            if ((rd_data_latched & c.mask) == (c.data & c.mask)) begin
              sq_q <= SQ_NEXT;
            end else if (poll_cnt_q >= POLL_TIMEOUT) begin
              poll_timeout <= 1'b1;
              sq_q         <= SQ_NEXT;
            end else begin
              poll_cnt_q <= poll_cnt_q + 32'd1;
              sq_q       <= SQ_FETCH;
            end
          end
        end

        SQ_NEXT: begin
          pc_q       <= pc_q + 1;
          poll_cnt_q <= 32'd0;
          sq_q       <= SQ_FETCH;
        end

        SQ_DONE: begin
          done <= 1'b1;
        end

        default: sq_q <= SQ_FETCH;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // AXI4-Lite write engine
  // -------------------------------------------------------------------------
  typedef enum logic [1:0] {WE_IDLE, WE_ADDR, WE_B} we_t;
  we_t we_q;
  logic aw_ok_q, w_ok_q;

  assign m_axi_awprot = 3'b000;
  assign m_axi_wstrb  = 4'hf;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q           <= WE_IDLE;
      m_axi_awaddr   <= '0;
      m_axi_awvalid  <= 1'b0;
      m_axi_wdata    <= '0;
      m_axi_wvalid   <= 1'b0;
      m_axi_bready   <= 1'b0;
      aw_ok_q        <= 1'b0;
      w_ok_q         <= 1'b0;
      wr_done        <= 1'b0;
    end else begin
      wr_done <= 1'b0;
      case (we_q)
        WE_IDLE: begin
          if (wr_start) begin
            m_axi_awaddr  <= wr_addr;
            m_axi_wdata   <= wr_data;
            m_axi_awvalid <= 1'b1;
            m_axi_wvalid  <= 1'b1;
            aw_ok_q       <= 1'b0;
            w_ok_q        <= 1'b0;
            we_q          <= WE_ADDR;
          end
        end
        WE_ADDR: begin
          if (m_axi_awvalid && m_axi_awready) begin m_axi_awvalid <= 1'b0; aw_ok_q <= 1'b1; end
          if (m_axi_wvalid  && m_axi_wready)  begin m_axi_wvalid  <= 1'b0; w_ok_q  <= 1'b1; end
          if ((aw_ok_q || (m_axi_awvalid && m_axi_awready)) &&
              (w_ok_q  || (m_axi_wvalid  && m_axi_wready))) begin
            m_axi_bready <= 1'b1;
            we_q         <= WE_B;
          end
        end
        WE_B: begin
          if (m_axi_bvalid && m_axi_bready) begin
            m_axi_bready <= 1'b0;
            wr_done      <= 1'b1;
            we_q         <= WE_IDLE;
          end
        end
        default: we_q <= WE_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // AXI4-Lite read engine
  // -------------------------------------------------------------------------
  typedef enum logic [1:0] {RE_IDLE, RE_ADDR, RE_DATA} re_t;
  re_t re_q;

  assign m_axi_arprot = 3'b000;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      re_q            <= RE_IDLE;
      m_axi_araddr    <= '0;
      m_axi_arvalid   <= 1'b0;
      m_axi_rready    <= 1'b0;
      rd_data_latched <= '0;
      rd_done         <= 1'b0;
    end else begin
      rd_done <= 1'b0;
      case (re_q)
        RE_IDLE: begin
          if (rd_start) begin
            m_axi_araddr  <= rd_addr;
            m_axi_arvalid <= 1'b1;
            re_q          <= RE_ADDR;
          end
        end
        RE_ADDR: begin
          if (m_axi_arvalid && m_axi_arready) begin
            m_axi_arvalid <= 1'b0;
            m_axi_rready  <= 1'b1;
            re_q          <= RE_DATA;
          end
        end
        RE_DATA: begin
          if (m_axi_rvalid && m_axi_rready) begin
            rd_data_latched <= m_axi_rdata;
            m_axi_rready    <= 1'b0;
            rd_done         <= 1'b1;
            re_q            <= RE_IDLE;
          end
        end
        default: re_q <= RE_IDLE;
      endcase
    end
  end

  // response codes are not checked: the register block always answers OKAY
  logic unused_resp;
  assign unused_resp = &{1'b0, m_axi_bresp, m_axi_rresp};

endmodule
