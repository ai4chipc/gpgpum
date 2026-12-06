// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- N-to-1 memory port arbiter with in-order response routing.
//
// Every core owns one memory port of its own.  This module merges N such ports
// into a single master port and routes every response back to the core that
// issued the corresponding request.
//
// The memory system is required to answer in request order.  That is what lets
// the module route responses without a tag extension: the core index of every
// granted request is pushed into a FIFO, and each response pops one entry.
// The testbench memory model, the L2 cache of this project and any in-order
// memory controller satisfy this requirement.  An out-of-order memory system
// would need the core index carried in the request and echoed in the response.
module gpu_mem_arbiter
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int N = NUM_CORES
) (
  input  logic                    clk,
  input  logic                    rst_n,

  // slave side: one port per core
  input  logic [N-1:0]            s_req_valid,
  output logic [N-1:0]            s_req_ready,
  input  logic [N*MEMREQ_W-1:0]   s_req_data,
  output logic [N-1:0]            s_rsp_valid,
  input  logic [N-1:0]            s_rsp_ready,
  output logic [N*MEMRSP_W-1:0]   s_rsp_data,

  // master side: the single port to the memory system
  output mem_req_t                m_req,
  input  logic                    m_req_ready,
  input  mem_rsp_t                m_rsp,
  output logic                    m_rsp_ready
);

  // round-robin pointer, advanced past the core that was just granted
  logic [$clog2(N > 1 ? N : 2)-1:0] rr_q;
  logic [N-1:0]                    grant;
  logic                            any_req;

  always_comb begin
    grant  = '0;
    any_req = 1'b0;
    for (int i = 0; i < N; i++) begin
      int unsigned idx;
      idx = (int'(rr_q) + i) % N;
      if (!any_req && s_req_valid[idx]) begin
        any_req    = 1'b1;
        grant[idx] = 1'b1;
      end
    end
  end

  // owner FIFO: one entry per granted request
  localparam int OWNER_W   = (N > 1) ? $clog2(N) : 1;
  localparam int OWNER_D   = (N > 1) ? 4 * N : 2;
  localparam int OWNER_CNT = $clog2(OWNER_D + 1);

  // core index of the granted request (declared before the owner FIFO, which
  // takes it as its data input)
  logic [OWNER_W-1:0] grant_id;
  always_comb begin
    grant_id = '0;
    for (int i = 0; i < N; i++) begin
      if (grant[i]) grant_id = OWNER_W'(i);
    end
  end

  logic                 own_in_valid, own_in_ready;
  logic                 own_out_valid, own_out_ready;
  logic [OWNER_W-1:0]   own_out_data;
  logic [OWNER_CNT-1:0] own_count;

  gpu_fifo #(
    .DATA_W (OWNER_W),
    .DEPTH  (OWNER_D)
  ) u_owner (
    .clk(clk), .rst_n(rst_n),
    .in_valid(own_in_valid), .in_ready(own_in_ready), .in_data(grant_id),
    .out_valid(own_out_valid), .out_ready(own_out_ready), .out_data(own_out_data),
    .count(own_count)
  );

  // A request may only be issued while the owner FIFO has room for its record.
  // Without this backpressure the master port would accept a request whose owner
  // is dropped, and the response would be routed to the wrong core.
  always_comb begin
    m_req = '0;
    for (int i = 0; i < N; i++) begin
      if (grant[i]) m_req = mem_req_t'(s_req_data[i*MEMREQ_W +: MEMREQ_W]);
    end
    m_req.valid = any_req && own_in_ready;
  end

  assign s_req_ready = grant & {N{m_req_ready && own_in_ready}};

  assign own_in_valid = m_req.valid && m_req_ready;

  // response routing
  always_comb begin
    s_rsp_valid = '0;
    if (own_out_valid) begin
      for (int i = 0; i < N; i++) begin
        if (OWNER_W'(i) == own_out_data) s_rsp_valid[i] = m_rsp.valid;
      end
    end
  end

  always_comb begin
    m_rsp_ready = 1'b0;
    if (own_out_valid) begin
      for (int i = 0; i < N; i++) begin
        if (OWNER_W'(i) == own_out_data) m_rsp_ready = s_rsp_ready[i];
      end
    end
  end

  assign own_out_ready = own_out_valid && m_rsp.valid && m_rsp_ready;

  // The response record is broadcast to every slave, but the valid bit is
  // masked per slave: a core must never see the response of another core's
  // request, because the warp field alone does not identify the requester.
  always_comb begin
    s_rsp_data = '0;
    for (int i = 0; i < N; i++) begin
      mem_rsp_t r;
      r       = m_rsp;
      r.valid = own_out_valid && m_rsp.valid && (OWNER_W'(i) == own_out_data);
      s_rsp_data[i*MEMRSP_W +: MEMRSP_W] = r;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rr_q <= '0;
    end else if (own_in_valid && own_in_ready) begin
      rr_q <= (grant_id == OWNER_W'(N-1)) ? '0 : (grant_id + 1'b1);
    end
  end

endmodule
