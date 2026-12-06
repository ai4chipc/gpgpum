// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- shared L2 cache.
//
// The L2 is the coherence point of the device: every core reaches memory
// through it, so it is the only place that has to know who may hold a copy of
// a line.
//
// Policy
//   * read-allocate for ordinary and instruction reads; a miss fetches the
//     whole line from memory and installs it.
//   * write-through without write-allocate: a store is forwarded to memory
//     unchanged, the L2 copy of the line is dropped and every L1 copy is
//     invalidated.  Memory therefore always holds the newest value, which is
//     what lets the host and the testbench read results without a flush, and
//     it removes dirty-line writeback from this revision.
//   * atomic operations are forwarded to memory unchanged as well.  The L2
//     serialises requests, so the read-modify-write at memory is atomic with
//     respect to every other core, and the same invalidation as for a store
//     keeps the caches from holding the pre-atomic value.
//   * non-cacheable accesses are forwarded and never allocate.
//   * one request at a time, so responses are in request order.  That is the
//     contract the arbiter in front of the L2 relies on.
//
// Invalidation handshake
//   inv_valid is presented as a level to every L1 at once and is held until
//   every L1 has answered with a one-cycle ack.  The response of the store
//   that caused the invalidation is only released after that, so a program
//   that synchronises through memory cannot observe a stale L1 line.
//
// Two downstream ports
//   Instruction traffic leaves through the instruction port and everything
//   else through the data port, chosen by the attribute of the request that
//   started the transaction.  This keeps the top-level memory interface of
//   the device unchanged while still giving a single shared L2.
module gpu_cache_l2
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int SETS       = 256,
  parameter int WAYS       = 4,
  parameter int LINE_BYTES = 64,
  parameter int N_PORTS    = 2
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // clear every valid bit (after reset and on every kernel launch)
  input  logic                          flush,

  // upstream: the L1 arbiter
  input  mem_req_t                      s_req,
  output logic                          s_req_ready,
  output mem_rsp_t                      s_rsp,
  input  logic                          s_rsp_ready,

  // downstream: instruction memory port
  output mem_req_t                      if_req,
  input  logic                          if_req_ready,
  input  mem_rsp_t                      if_rsp,
  output logic                          if_rsp_ready,

  // downstream: data memory port
  output mem_req_t                      dm_req,
  input  logic                          dm_req_ready,
  input  mem_rsp_t                      dm_rsp,
  output logic                          dm_rsp_ready,

  // invalidation broadcast, one ack bit per L1 cache
  output logic                          inv_valid,
  output logic [MEM_ADDR_WIDTH-1:0]     inv_addr,
  input  logic [N_PORTS-1:0]            inv_ack,

  // performance events, one strobe per cycle
  output logic                          ev_hit,
  output logic                          ev_miss,
  output logic                          ev_fill,
  output logic                          ev_store,
  output logic                          ev_bypass
);

  localparam int OFFSET_W    = $clog2(LINE_BYTES);
  localparam int BEAT_OFF_W  = $clog2(MEM_BEAT_BYTES);
  localparam int BEATS       = LINE_BYTES / MEM_BEAT_BYTES;
  localparam int BEAT_IDX_W  = (BEATS > 1) ? $clog2(BEATS) : 1;
  localparam int SET_W       = (SETS > 1) ? $clog2(SETS) : 1;
  localparam int WAY_W       = (WAYS > 1) ? $clog2(WAYS) : 1;
  localparam int TAG_W       = MEM_ADDR_WIDTH - OFFSET_W - SET_W;
  localparam int TAG_ENTRY_W = (((TAG_W + 1) + 7) / 8) * 8;
  localparam int LINE_W      = LINE_BYTES * 8;
  localparam int WALK_W      = (SETS > 1) ? $clog2(SETS + 1) : 2;

  generate
    if ((SETS & (SETS - 1)) != 0) begin : g_sets_not_pow2
      $error("gpu_cache_l2: SETS must be a power of two");
    end
    if ((WAYS & (WAYS - 1)) != 0) begin : g_ways_not_pow2
      $error("gpu_cache_l2: WAYS must be a power of two");
    end
    if ((LINE_BYTES % MEM_BEAT_BYTES) != 0) begin : g_line_not_beat
      $error("gpu_cache_l2: LINE_BYTES must be a multiple of MEM_BEAT_BYTES");
    end
  endgenerate

  // -------------------------------------------------------------------------
  // address decomposition
  // -------------------------------------------------------------------------
  function automatic logic [SET_W-1:0] set_of(input logic [MEM_ADDR_WIDTH-1:0] a);
    return SET_W'((a >> OFFSET_W) & MEM_ADDR_WIDTH'(SETS - 1));
  endfunction

  function automatic logic [TAG_W-1:0] tag_of(input logic [MEM_ADDR_WIDTH-1:0] a);
    return TAG_W'(a >> (OFFSET_W + SET_W));
  endfunction

  function automatic logic [BEAT_IDX_W-1:0] beat_of(input logic [MEM_ADDR_WIDTH-1:0] a);
    return BEAT_IDX_W'((a >> BEAT_OFF_W) & MEM_ADDR_WIDTH'(BEATS - 1));
  endfunction

  function automatic logic [MEM_ADDR_WIDTH-1:0] line_of(input logic [MEM_ADDR_WIDTH-1:0] a);
    return a & ~(MEM_ADDR_WIDTH'(LINE_BYTES) - MEM_ADDR_WIDTH'(1));
  endfunction

  function automatic logic [MEM_DATA_WIDTH-1:0] beat_of_line(
      input logic [LINE_W-1:0] line, input logic [BEAT_IDX_W-1:0] idx);
    return line[int'(idx) * MEM_DATA_WIDTH +: MEM_DATA_WIDTH];
  endfunction

  // -------------------------------------------------------------------------
  // state
  // -------------------------------------------------------------------------
  localparam logic [3:0] ST_IDLE      = 4'd0;
  localparam logic [3:0] ST_LOOKUP    = 4'd1;
  localparam logic [3:0] ST_TAGWAIT   = 4'd2;
  localparam logic [3:0] ST_FILL_REQ  = 4'd3;
  localparam logic [3:0] ST_FILL_W    = 4'd4;
  localparam logic [3:0] ST_INSTALL   = 4'd5;
  localparam logic [3:0] ST_RESP      = 4'd6;
  localparam logic [3:0] ST_BYP_REQ   = 4'd7;
  localparam logic [3:0] ST_BYP_W     = 4'd8;
  localparam logic [3:0] ST_CLR_READ  = 4'd9;
  localparam logic [3:0] ST_CLR_WRITE = 4'd10;
  localparam logic [3:0] ST_WB_REQ    = 4'd11;
  localparam logic [3:0] ST_WB_W      = 4'd12;
  localparam logic [3:0] ST_WB_WAIT   = 4'd13;

  logic [3:0]                state_q;
  mem_req_t                  req_q;
  mem_rsp_t                  rsp_q;
  logic [SET_W-1:0]          req_set_q;
  logic [TAG_W-1:0]          req_tag_q;
  logic [BEAT_IDX_W-1:0]     req_beat_q;
  logic [MEM_ADDR_WIDTH-1:0] req_line_q;
  logic [BEAT_IDX_W-1:0]     fill_beat_q;
  logic [LINE_W-1:0]         fill_buf_q;
  logic                      fill_err_q;
  logic [7:0]                victim_cnt_q;
  logic                      sel_fetch_q;

  logic [WALK_W-1:0]         walk_set_q;
  logic                      walk_busy_q;

  logic [N_PORTS-1:0]        inv_mask_q;
  logic                      inv_active_q;
  logic [MEM_ADDR_WIDTH-1:0] inv_addr_q;

  // -------------------------------------------------------------------------
  // request classification
  // -------------------------------------------------------------------------
  logic path_bypass, path_write;
  always_comb begin
    path_bypass = (s_req.attr == MEM_ATTR_IO);
    path_write  = !path_bypass && (s_req.write || (s_req.attr == MEM_ATTR_AMO));
  end

  // -------------------------------------------------------------------------
  // tag and data arrays, one pair per way
  // -------------------------------------------------------------------------
  logic [WAYS-1:0]                  tag_ren, tag_wen, dat_ren, dat_wen;
  logic [SET_W-1:0]                 tag_raddr, tag_waddr;
  logic [WAYS-1:0][TAG_ENTRY_W-1:0] tag_rdata, tag_wdata;
  logic [WAYS-1:0][LINE_W-1:0]      dat_rdata;
  logic [LINE_W-1:0]                dat_wdata;

  genvar gw;
  generate
    for (gw = 0; gw < WAYS; gw++) begin : g_way
      gpu_sram_1r1w #(
        .DATA_W (TAG_ENTRY_W),
        .DEPTH  (SETS)
      ) u_tag (
        .clk    (clk),
        .rst_n  (rst_n),
        .ren    (tag_ren[gw]),
        .raddr  (tag_raddr),
        .rdata  (tag_rdata[gw]),
        .rvalid (),
        .wen    (tag_wen[gw]),
        .waddr  (tag_waddr),
        .wbe    ({(TAG_ENTRY_W / 8){1'b1}}),
        .wdata  (tag_wdata[gw])
      );

      gpu_sram_1r1w #(
        .DATA_W (LINE_W),
        .DEPTH  (SETS)
      ) u_dat (
        .clk    (clk),
        .rst_n  (rst_n),
        .ren    (dat_ren[gw]),
        .raddr  (tag_raddr),
        .rdata  (dat_rdata[gw]),
        .rvalid (),
        .wen    (dat_wen[gw]),
        .waddr  (tag_waddr),
        .wbe    ({(LINE_W / 8){1'b1}}),
        .wdata  (dat_wdata)
      );
    end
  endgenerate

  // -------------------------------------------------------------------------
  // request acceptance
  // -------------------------------------------------------------------------
  // The tag read of a cacheable request is issued in the accepting cycle.
  logic acc;
  assign acc = s_req.valid && s_req_ready;
  assign s_req_ready = !walk_busy_q &&
                       ((state_q == ST_IDLE) || ((state_q == ST_RESP) && s_rsp_ready));

  // -------------------------------------------------------------------------
  // array access arbitration: flush walk first, then the request
  // -------------------------------------------------------------------------
  logic [WAY_W-1:0] victim_way;
  assign victim_way = WAY_W'((int'(victim_cnt_q) + int'(req_set_q)) % WAYS);

  always_comb begin
    tag_ren   = '0;
    tag_wen   = '0;
    tag_raddr = req_set_q;
    tag_waddr = req_set_q;
    tag_wdata = '0;
    dat_ren   = '0;
    dat_wen   = '0;
    dat_wdata = fill_buf_q;

    if (walk_busy_q) begin
      // the walk only runs while the request path is idle, so it never has to
      // arbitrate against a lookup
      tag_waddr = walk_set_q[SET_W-1:0];
      tag_wen   = {WAYS{1'b1}};
    end else if (state_q == ST_LOOKUP) begin
      tag_ren = {WAYS{1'b1}};
      dat_ren = {WAYS{1'b1}};
    end else if (acc && !path_bypass && !path_write) begin
      tag_raddr = set_of(s_req.addr);
      tag_ren   = {WAYS{1'b1}};
      dat_ren   = {WAYS{1'b1}};
    end else if (state_q == ST_CLR_READ) begin
      tag_ren = {WAYS{1'b1}};
    end else if (state_q == ST_CLR_WRITE) begin
      for (int w = 0; w < WAYS; w++) begin
        if (tag_rdata[w][TAG_W:1] == req_tag_q) begin
          tag_wen[w]   = 1'b1;
          tag_wdata[w] = {tag_rdata[w][TAG_ENTRY_W-1:1], 1'b0};
        end
      end
    end else if (state_q == ST_INSTALL) begin
      dat_wen[victim_way]   = 1'b1;
      tag_wen[victim_way]   = 1'b1;
      tag_wdata[victim_way] = {{(TAG_ENTRY_W-TAG_W-1){1'b0}}, req_tag_q, 1'b1};
    end
  end

  // -------------------------------------------------------------------------
  // hit detection
  // -------------------------------------------------------------------------
  logic [WAYS-1:0]  way_hit;
  logic             hit;
  logic [WAY_W-1:0] hit_way;

  always_comb begin
    for (int w = 0; w < WAYS; w++) begin
      way_hit[w] = tag_rdata[w][0] && (tag_rdata[w][TAG_W:1] == req_tag_q);
    end
    hit     = |way_hit;
    hit_way = '0;
    for (int w = WAYS - 1; w >= 0; w--) begin
      if (way_hit[w]) hit_way = WAY_W'(w);
    end
  end

  // -------------------------------------------------------------------------
  // ports
  // -------------------------------------------------------------------------

  always_comb begin
    s_rsp       = rsp_q;
    s_rsp.valid = (state_q == ST_RESP);
  end

  mem_req_t m_req;
  logic     m_req_ready;
  mem_rsp_t m_rsp;
  logic     m_rsp_ready;

  always_comb begin
    m_req = '0;
    if ((state_q == ST_BYP_REQ) || (state_q == ST_WB_REQ)) begin
      m_req       = req_q;
      m_req.valid = 1'b1;
    end else if (state_q == ST_FILL_REQ) begin
      m_req.valid  = 1'b1;
      m_req.addr   = req_line_q + MEM_ADDR_WIDTH'(fill_beat_q) * MEM_ADDR_WIDTH'(MEM_BEAT_BYTES);
      m_req.write  = 1'b0;
      m_req.size   = 8'(MEM_BEAT_BYTES);
      m_req.attr   = req_q.attr;
      m_req.data   = '0;
      m_req.be     = '0;
      m_req.warp   = req_q.warp;
      m_req.tag    = req_q.tag;
      m_req.amo_op = '0;
      m_req.data2  = '0;
    end
  end

  assign m_rsp_ready = (state_q == ST_FILL_W) || (state_q == ST_BYP_W) ||
                       (state_q == ST_WB_W);

  // the attribute of the request that started the transaction selects the port
  assign if_req       = sel_fetch_q ? m_req : '0;
  assign dm_req       = sel_fetch_q ? '0   : m_req;
  assign m_req_ready  = sel_fetch_q ? if_req_ready : dm_req_ready;
  assign m_rsp        = sel_fetch_q ? if_rsp : dm_rsp;
  assign if_rsp_ready = sel_fetch_q ? m_rsp_ready : 1'b0;
  assign dm_rsp_ready = sel_fetch_q ? 1'b0 : m_rsp_ready;

  assign inv_valid = inv_active_q;
  assign inv_addr  = inv_addr_q;

  // one bit per L1 still owing an ack; pre-charged to all ones while idle
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      inv_mask_q <= '1;
    end else if (inv_active_q) begin
      inv_mask_q <= inv_mask_q & ~inv_ack;
    end else begin
      inv_mask_q <= '1;
    end
  end

  // -------------------------------------------------------------------------
  // flush walk
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      walk_busy_q <= 1'b1;
      walk_set_q  <= '0;
    end else if (flush) begin
      walk_busy_q <= 1'b1;
      walk_set_q  <= '0;
    end else if (walk_busy_q && (state_q == ST_IDLE)) begin
      if (walk_set_q == WALK_W'(SETS - 1)) walk_busy_q <= 1'b0;
      else                               walk_set_q  <= walk_set_q + 1'b1;
    end
  end

  // -------------------------------------------------------------------------
  // request sequencing
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q      <= ST_IDLE;
      req_q        <= '0;
      rsp_q        <= '0;
      req_set_q    <= '0;
      req_tag_q    <= '0;
      req_beat_q   <= '0;
      req_line_q   <= '0;
      fill_beat_q  <= '0;
      fill_buf_q   <= '0;
      fill_err_q   <= 1'b0;
      victim_cnt_q <= '0;
      sel_fetch_q  <= 1'b0;
      inv_active_q <= 1'b0;
      inv_addr_q   <= '0;
    end else begin
      case (state_q)
        ST_IDLE, ST_RESP: begin
          if (acc) begin
            req_q       <= s_req;
            req_set_q   <= set_of(s_req.addr);
            req_tag_q   <= tag_of(s_req.addr);
            req_beat_q  <= beat_of(s_req.addr);
            req_line_q  <= line_of(s_req.addr);
            sel_fetch_q <= (s_req.attr == MEM_ATTR_FETCH);
            if (path_bypass) begin
              state_q <= ST_BYP_REQ;
            end else if (path_write) begin
              // every copy of the line has to go before the store is visible
              inv_addr_q   <= line_of(s_req.addr);
              inv_active_q <= 1'b1;
              state_q      <= ST_CLR_READ;
            end else begin
              state_q <= ST_TAGWAIT;
            end
          end else if ((state_q == ST_RESP) && s_rsp.valid && s_rsp_ready) begin
            state_q <= ST_IDLE;
          end
        end

        ST_LOOKUP: begin
          if (!walk_busy_q) state_q <= ST_TAGWAIT;
        end

        ST_TAGWAIT: begin
          if (walk_busy_q) begin
            state_q <= ST_LOOKUP;
          end else if (hit) begin
            rsp_q.data  <= beat_of_line(dat_rdata[hit_way], req_beat_q);
            rsp_q.warp  <= req_q.warp;
            rsp_q.tag   <= req_q.tag;
            rsp_q.error <= 1'b0;
            state_q     <= ST_RESP;
          end else begin
            fill_beat_q <= '0;
            fill_err_q  <= 1'b0;
            state_q     <= ST_FILL_REQ;
          end
        end

        ST_FILL_REQ: begin
          if (m_req_ready) state_q <= ST_FILL_W;
        end

        ST_FILL_W: begin
          if (m_rsp.valid) begin
            fill_buf_q[int'(fill_beat_q) * MEM_DATA_WIDTH +: MEM_DATA_WIDTH] <= m_rsp.data;
            fill_err_q <= fill_err_q | m_rsp.error;
            if (fill_beat_q == BEAT_IDX_W'(BEATS - 1)) begin
              state_q <= ST_INSTALL;
            end else begin
              fill_beat_q <= fill_beat_q + 1'b1;
              state_q     <= ST_FILL_REQ;
            end
          end
        end

        ST_INSTALL: begin
          if (!walk_busy_q) begin
            victim_cnt_q <= victim_cnt_q + 8'd1;
            rsp_q.data   <= beat_of_line(fill_buf_q, req_beat_q);
            rsp_q.warp   <= req_q.warp;
            rsp_q.tag    <= req_q.tag;
            rsp_q.error  <= fill_err_q;
            state_q      <= ST_RESP;
          end
        end

        ST_BYP_REQ: begin
          if (m_req_ready) state_q <= ST_BYP_W;
        end

        ST_BYP_W: begin
          if (m_rsp.valid) begin
            rsp_q   <= m_rsp;
            state_q <= ST_RESP;
          end
        end

        ST_CLR_READ: begin
          if (!walk_busy_q) state_q <= ST_CLR_WRITE;
        end

        ST_CLR_WRITE: begin
          if (!walk_busy_q) state_q <= ST_WB_REQ;
        end

        ST_WB_REQ: begin
          if (m_req_ready) state_q <= ST_WB_W;
        end

        ST_WB_W: begin
          if (m_rsp.valid) begin
            rsp_q   <= m_rsp;
            state_q <= ST_WB_WAIT;
          end
        end

        ST_WB_WAIT: begin
          // the store only becomes visible to the requester once every L1 has
          // dropped its copy
          if (inv_mask_q == '0) begin
            inv_active_q <= 1'b0;
            state_q      <= ST_RESP;
          end
        end

        default: state_q <= ST_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // performance events
  // -------------------------------------------------------------------------
  assign ev_hit    = (state_q == ST_TAGWAIT) && !walk_busy_q && hit;
  assign ev_miss   = (state_q == ST_TAGWAIT) && !walk_busy_q && !hit;
  assign ev_fill   = (state_q == ST_INSTALL) && !walk_busy_q;
  assign ev_store  = acc && path_write;
  assign ev_bypass = acc && path_bypass;

endmodule
