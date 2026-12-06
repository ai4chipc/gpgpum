// ----------------------------------------------------------------------------
// gpgpu_mem_to_axi4.sv -- GPU memory port to AXI4 master (board DDR / HBM).
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// This is the production device memory path.  It speaks the same GPU-side beat
// protocol as gpgpu_devmem.sv and issues AXI4 transactions to a memory
// controller in the platform (the AMD AVED platform routes them to its two
// DDR4 channels through the NoC).
//
// One request is in flight at a time.  That is a deliberate choice:
//
//   * the GPU memory ports require responses in request order, and a single
//     outstanding transaction makes that trivially true without a reorder
//     buffer;
//   * the A-extension atomics have to be atomic with respect to every other
//     access, and holding the bridge for the whole read-modify-write makes
//     that true without a lock that the memory controller would have to
//     honour.
//
// The cost is bandwidth: a cache line fill is 2 beats of 32 bytes, so a line
// costs two serialised transactions.  Widening this to a small outstanding
// queue is a Phase 10 performance item, not a correctness one.
//
// AXI4 has no atomic transactions, so AMO requests are performed as an AXI4
// read followed by an AXI4 write, with no other GPU request admitted in
// between.  That is correct for a single GPU master.  It would stop being
// correct the moment a second master (for example a DMA engine) could reach
// the same memory, which is why the atomics of this project are specified to
// be performed inside the memory system rather than by a peer.
// ----------------------------------------------------------------------------
module gpgpu_mem_to_axi4
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int AXI_ADDR_W = 48,
  parameter int AXI_ID_W   = 4,
  parameter int AP0_BYTES  = 8388608,
  parameter int AP1_BYTES  = 1048576,
  parameter int AP2_BYTES  = 2097152
) (
  input  logic                      clk,
  input  logic                      rst_n,

  // GPU side
  input  mem_req_t                  g_req,
  output logic                      g_req_ready,
  output mem_rsp_t                  g_rsp,
  input  logic                      g_rsp_ready,

  // AXI4 master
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

  // apertures, same meaning as in gpgpu_devmem.sv
  input  logic [63:0]               ap0_base,
  input  logic [63:0]               ap1_base,
  input  logic [63:0]               ap2_base,

  output logic [31:0]               err_count
);

  localparam int BEAT_OFF_W = $clog2(MEM_BEAT_BYTES);
  localparam logic [2:0]  AXSIZE  = 3'(BEAT_OFF_W);

  // -------------------------------------------------------------------------
  // aperture decode
  // -------------------------------------------------------------------------
  logic [63:0] a, off0, off1, off2, phys;
  logic        hit0, hit1, hit2, hit, misaligned;

  always_comb begin
    a          = {16'd0, g_req.addr};
    off0       = a - ap0_base;
    off1       = a - ap1_base;
    off2       = a - ap2_base;
    hit0       = (a >= ap0_base) && (off0 < 64'(AP0_BYTES));
    hit1       = (a >= ap1_base) && (off1 < 64'(AP1_BYTES));
    hit2       = (a >= ap2_base) && (off2 < 64'(AP2_BYTES));
    hit        = hit0 | hit1 | hit2;
    if (hit0)      phys = off0;
    else if (hit1) phys = off1 + 64'(AP0_BYTES);
    else           phys = off2 + 64'(AP0_BYTES) + 64'(AP1_BYTES);
    misaligned = (g_req.addr[BEAT_OFF_W-1:0] != '0);
  end

  // -------------------------------------------------------------------------
  // atomic update, identical to gpgpu_devmem.sv and to the testbench
  // -------------------------------------------------------------------------
  function automatic logic [MEM_DATA_WIDTH-1:0] amo_new_beat(
      input logic [MEM_DATA_WIDTH-1:0] orig,
      input logic [MEM_DATA_WIDTH-1:0] wdata,
      input logic [MEM_BEAT_BYTES-1:0] be,
      input logic [4:0]                amo_op,
      input logic [63:0]               data2);
    logic [MEM_DATA_WIDTH-1:0] nxt;
    logic [63:0] old_v, new_v, res_v, old_s, new_s;
    int off, size;
    nxt  = orig;
    off  = 0;
    size = 0;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if (be[b]) begin
        if (size == 0) off = b;
        size++;
      end
    end
    if (size == 0) return nxt;
    old_v = '0;
    new_v = '0;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if ((b < size) && (b < 8) && ((off + b) < MEM_BEAT_BYTES)) begin
        old_v[b*8 +: 8] = orig[(off+b)*8 +: 8];
        new_v[b*8 +: 8] = wdata[(off+b)*8 +: 8];
      end
    end
    if (size == 4) begin
      old_s = {{32{old_v[31]}}, old_v[31:0]};
      new_s = {{32{new_v[31]}}, new_v[31:0]};
    end else begin
      old_s = old_v;
      new_s = new_v;
    end
    res_v = old_v;
    case (amo_op)
      AMO_ADD:  res_v = old_v + new_v;
      AMO_SWAP: res_v = new_v;
      AMO_XOR:  res_v = old_v ^ new_v;
      AMO_AND:  res_v = old_v & new_v;
      AMO_OR:   res_v = old_v | new_v;
      AMO_MIN:  res_v = (old_s < new_s) ? old_v : new_v;
      AMO_MAX:  res_v = (old_s > new_s) ? old_v : new_v;
      AMO_MINU: res_v = (old_v < new_v) ? old_v : new_v;
      AMO_MAXU: res_v = (old_v > new_v) ? old_v : new_v;
      AMO_CAS:  res_v = (old_v == data2) ? new_v : old_v;
      AMO_LR:   res_v = old_v;
      AMO_SC:   res_v = new_v;
      default:  res_v = old_v;
    endcase
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if ((b < size) && (b < 8) && ((off + b) < MEM_BEAT_BYTES)) begin
        nxt[(off+b)*8 +: 8] = res_v[b*8 +: 8];
      end
    end
    return nxt;
  endfunction

  // -------------------------------------------------------------------------
  // sequencer
  // -------------------------------------------------------------------------
  // AW and W are presented together and both must be accepted before the
  // write response is awaited, so a single state covers the write address and
  // write data phases.
  typedef enum logic [2:0] {
    A_IDLE, A_AR, A_R, A_AW, A_B, A_RESP
  } st_t;
  st_t st_q;

  logic                        q_write, q_amo;
  logic [4:0]                  q_amo_op;
  logic [63:0]                 q_data2;
  logic [MEM_DATA_WIDTH-1:0]   q_wdata;
  logic [MEM_BEAT_BYTES-1:0]   q_be;
  logic [WARP_W-1:0]           q_warp;
  logic [7:0]                  q_tag;
  logic [AXI_ADDR_W-1:0]       q_addr;
  logic [MEM_DATA_WIDTH-1:0]   q_old;
  logic                        q_rerr;
  logic                        aw_done, w_done;

  assign g_req_ready = (st_q == A_IDLE);

  // ---- AXI write address / data ----
  assign m_axi_awid    = '0;
  assign m_axi_awaddr  = q_addr;
  assign m_axi_awlen   = 8'd0;
  assign m_axi_awsize  = AXSIZE;
  assign m_axi_awburst = 2'b01;
  assign m_axi_awvalid = (st_q == A_AW) && !aw_done;

  always_comb begin
    m_axi_wdata = q_wdata;
    m_axi_wstrb = q_be;
    if (q_amo) begin
      m_axi_wdata = amo_new_beat(q_old, q_wdata, q_be, q_amo_op, q_data2);
      m_axi_wstrb = '1;
    end
  end
  assign m_axi_wlast  = 1'b1;
  assign m_axi_wvalid = (st_q == A_AW) && !w_done;
  assign m_axi_bready = (st_q == A_B);

  // ---- AXI read ----
  assign m_axi_arid    = '0;
  assign m_axi_araddr  = q_addr;
  assign m_axi_arlen   = 8'd0;
  assign m_axi_arsize  = AXSIZE;
  assign m_axi_arburst = 2'b01;
  assign m_axi_arvalid = (st_q == A_AR);
  assign m_axi_rready  = (st_q == A_R);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st_q      <= A_IDLE;
      q_write   <= 1'b0;
      q_amo     <= 1'b0;
      q_amo_op  <= '0;
      q_data2   <= '0;
      q_wdata   <= '0;
      q_be      <= '0;
      q_warp    <= '0;
      q_tag     <= '0;
      q_addr    <= '0;
      q_old     <= '0;
      q_rerr    <= 1'b0;
      aw_done   <= 1'b0;
      w_done    <= 1'b0;
      g_rsp     <= '0;
      err_count <= '0;
    end else begin
      case (st_q)
        A_IDLE: begin
          if (g_req.valid) begin
            q_write  <= g_req.write;
            q_amo    <= (g_req.attr == MEM_ATTR_AMO);
            q_amo_op <= g_req.amo_op;
            q_data2  <= g_req.data2;
            q_wdata  <= g_req.data;
            q_be     <= g_req.be;
            q_warp   <= g_req.warp;
            q_tag    <= g_req.tag;
            q_addr   <= phys[AXI_ADDR_W-1:0];
            q_rerr   <= 1'b0;
            aw_done  <= 1'b0;
            w_done   <= 1'b0;
            if (!hit || misaligned) begin
              g_rsp.valid <= 1'b1;
              g_rsp.data  <= '0;
              g_rsp.warp  <= g_req.warp;
              g_rsp.tag   <= g_req.tag;
              g_rsp.error <= 1'b1;
              err_count   <= err_count + 32'd1;
              st_q        <= A_RESP;
            end else if (g_req.write && (g_req.attr != MEM_ATTR_AMO)) begin
              st_q <= A_AW;
            end else begin
              st_q <= A_AR;
            end
          end
        end

        A_AR: begin
          if (m_axi_arready) st_q <= A_R;
        end

        A_R: begin
          if (m_axi_rvalid) begin
            q_old  <= m_axi_rdata;
            q_rerr <= (m_axi_rresp != 2'b00);
            if (q_amo && q_write) begin
              st_q <= A_AW;
            end else begin
              g_rsp.valid <= 1'b1;
              g_rsp.data  <= m_axi_rdata;
              g_rsp.warp  <= q_warp;
              g_rsp.tag   <= q_tag;
              g_rsp.error <= (m_axi_rresp != 2'b00);
              st_q        <= A_RESP;
            end
          end
        end

        A_AW: begin
          if (m_axi_awready) aw_done <= 1'b1;
          if (m_axi_wready)  w_done  <= 1'b1;
          if ((aw_done || m_axi_awready) && (w_done || m_axi_wready)) st_q <= A_B;
        end

        A_B: begin
          if (m_axi_bvalid) begin
            g_rsp.valid <= 1'b1;
            g_rsp.warp  <= q_warp;
            g_rsp.tag   <= q_tag;
            g_rsp.error <= (m_axi_bresp != 2'b00) | q_rerr;
            g_rsp.data  <= q_amo ? q_old : '0;
            st_q        <= A_RESP;
          end
        end

        A_RESP: begin
          if (g_rsp_ready) begin
            g_rsp.valid <= 1'b0;
            st_q        <= A_IDLE;
          end
        end

        default: st_q <= A_IDLE;
      endcase
    end
  end

endmodule
