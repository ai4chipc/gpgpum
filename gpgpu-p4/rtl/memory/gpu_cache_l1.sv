// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- L1 cache.  The same module is used as the per-core
// instruction cache (READ_ONLY = 1) and as the per-core data cache
// (READ_ONLY = 0).
//
// Policy
//   * read-allocate: a read miss fetches the whole line from the next level
//     and installs it.
//   * no write-allocate: stores, atomic operations and non-cacheable accesses
//     are forwarded to the next level unchanged.  The next level owns
//     coherence and answers every store by invalidating the line in all L1
//     caches, so a store can never leave a stale copy behind here.
//   * one request at a time, so responses are naturally in order and no
//     reorder buffer is needed.
//
// Storage
//   WAYS independent 1R1W tag arrays and WAYS independent 1R1W data arrays,
//   one pair per way, so every way of a set is compared in a single cycle.
//   A tag entry is {pad, tag, valid}; the arrays are never reset (an SRAM
//   macro cannot clear itself in one cycle), so the valid bits are cleared by
//   a hardware walk after reset and again on every kernel launch.  The second
//   walk is required because the host may rewrite memory between launches and
//   the caches have no way to observe that.
//
// Replacement
//   A single global round-robin counter offset by the set index picks the
//   victim.  This needs no per-set state, which keeps the tag arrays free of
//   replacement bits.
//
// Invalidation
//   The next level presents inv_valid as a level until this cache answers with
//   a one-cycle inv_ack.  The invalidation has priority over the tag arrays;
//   the request path simply redoes its lookup afterwards, so it never has to
//   reason about a lookup that raced with an invalidation.  An invalidation
//   that arrives while a line is being filled drops the install instead.
module gpu_cache_l1
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int SETS       = 128,
  parameter int WAYS       = 2,
  parameter int LINE_BYTES = 64,
  parameter bit READ_ONLY  = 1'b0
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // clear every valid bit (after reset and on every kernel launch)
  input  logic                          flush,

  // upstream: the fetch unit or the load/store unit
  input  mem_req_t                      s_req,
  output logic                          s_req_ready,
  output mem_rsp_t                      s_rsp,
  input  logic                          s_rsp_ready,

  // downstream: the next level of the hierarchy
  output mem_req_t                      m_req,
  input  logic                          m_req_ready,
  input  mem_rsp_t                      m_rsp,
  output logic                          m_rsp_ready,

  // line invalidation from the next level
  input  logic                          inv_valid,
  input  logic [MEM_ADDR_WIDTH-1:0]     inv_addr,
  output logic                          inv_ack,

  // performance events, one strobe per cycle
  output logic                          ev_hit,
  output logic                          ev_miss,
  output logic                          ev_inv,
  output logic                          ev_fill,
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
      $error("gpu_cache_l1: SETS must be a power of two");
    end
    if ((WAYS & (WAYS - 1)) != 0) begin : g_ways_not_pow2
      $error("gpu_cache_l1: WAYS must be a power of two");
    end
    if ((LINE_BYTES % MEM_BEAT_BYTES) != 0) begin : g_line_not_beat
      $error("gpu_cache_l1: LINE_BYTES must be a multiple of MEM_BEAT_BYTES");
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

  // only ordinary reads are cached; everything else is forwarded unchanged
  function automatic logic cacheable(input mem_req_t r);
    if (READ_ONLY) return (!r.write) && (r.attr == MEM_ATTR_FETCH);
    return (!r.write) && (r.attr == MEM_ATTR_GLOBAL);
  endfunction

  // -------------------------------------------------------------------------
  // state
  // -------------------------------------------------------------------------
  localparam logic [3:0] ST_IDLE     = 4'd0;
  localparam logic [3:0] ST_LOOKUP   = 4'd1;
  localparam logic [3:0] ST_TAGWAIT  = 4'd2;
  localparam logic [3:0] ST_FILL_REQ = 4'd3;
  localparam logic [3:0] ST_FILL_W   = 4'd4;
  localparam logic [3:0] ST_INSTALL  = 4'd5;
  localparam logic [3:0] ST_RESP     = 4'd6;
  localparam logic [3:0] ST_BYP_REQ  = 4'd7;
  localparam logic [3:0] ST_BYP_W    = 4'd8;

  localparam logic [1:0] INV_IDLE  = 2'd0;
  localparam logic [1:0] INV_READ  = 2'd1;
  localparam logic [1:0] INV_WRITE = 2'd2;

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
  logic                      fill_drop_q;
  logic [7:0]                victim_cnt_q;

  logic [WALK_W-1:0]         walk_set_q;
  logic                      walk_busy_q;

  logic [1:0]                inv_state_q;
  logic                      inv_done_q;
  logic [SET_W-1:0]          inv_set_q;
  logic [TAG_W-1:0]          inv_tag_q;
  logic [MEM_ADDR_WIDTH-1:0] inv_line_q;

  logic                      inv_busy;
  assign inv_busy = inv_valid || (inv_state_q != INV_IDLE);
  assign inv_ack  = (inv_state_q == INV_WRITE);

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
  // A request may be accepted while the previous response is being handed
  // over, and its tag read is issued in the accepting cycle, so a hit costs two
  // cycles instead of four.  ST_LOOKUP stays for the case where an
  // invalidation landed between the read and its use.
  logic acc;
  assign acc = s_req.valid && s_req_ready;
  assign s_req_ready = !walk_busy_q && !inv_busy &&
                       ((state_q == ST_IDLE) || ((state_q == ST_RESP) && s_rsp_ready));

  // -------------------------------------------------------------------------
  // array access arbitration: invalidation, then flush walk, then the request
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

    if (inv_state_q == INV_READ) begin
      tag_raddr = inv_set_q;
      tag_ren   = {WAYS{1'b1}};
    end else if (inv_state_q == INV_WRITE) begin
      tag_waddr = inv_set_q;
      for (int w = 0; w < WAYS; w++) begin
        if (tag_rdata[w][TAG_W:1] == inv_tag_q) begin
          tag_wen[w]   = 1'b1;
          tag_wdata[w] = {tag_rdata[w][TAG_ENTRY_W-1:1], 1'b0};
        end
      end
    end else if (inv_valid && !inv_done_q) begin
      // an invalidation is about to take the arrays: keep them free
    end else if (walk_busy_q) begin
      // every entry of the set is rewritten, so no read is needed
      tag_waddr = walk_set_q[SET_W-1:0];
      tag_wen   = {WAYS{1'b1}};
    end else if (state_q == ST_LOOKUP) begin
      tag_ren = {WAYS{1'b1}};
      dat_ren = {WAYS{1'b1}};
    end else if (acc && cacheable(s_req)) begin
      tag_raddr = set_of(s_req.addr);
      tag_ren   = {WAYS{1'b1}};
      dat_ren   = {WAYS{1'b1}};
    end else if (state_q == ST_INSTALL) begin
      dat_wen[victim_way] = 1'b1;
      if (!fill_drop_q) begin
        tag_wen[victim_way]   = 1'b1;
        tag_wdata[victim_way] = {{(TAG_ENTRY_W-TAG_W-1){1'b0}}, req_tag_q, 1'b1};
      end
    end
  end

  // -------------------------------------------------------------------------
  // hit detection
  // -------------------------------------------------------------------------
  logic [WAYS-1:0]   way_hit;
  logic              hit;
  logic [WAY_W-1:0]  hit_way;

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
    s_rsp.valid = (state_q == ST_RESP) && !inv_busy;
  end

  always_comb begin
    m_req = '0;
    if (state_q == ST_BYP_REQ) begin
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

  assign m_rsp_ready = (state_q == ST_FILL_W) || (state_q == ST_BYP_W);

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
    end else if (walk_busy_q) begin
      if (inv_valid || (inv_state_q != INV_IDLE)) begin
        // the invalidation owns the arrays this cycle
      end else if (walk_set_q == WALK_W'(SETS - 1)) begin
        walk_busy_q <= 1'b0;
      end else begin
        walk_set_q <= walk_set_q + 1'b1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // invalidation
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      inv_state_q <= INV_IDLE;
      inv_done_q  <= 1'b0;
      inv_set_q   <= '0;
      inv_tag_q   <= '0;
      inv_line_q  <= '0;
    end else begin
      if (!inv_valid) inv_done_q <= 1'b0;
      case (inv_state_q)
        INV_IDLE: begin
          if (inv_valid && !inv_done_q) begin
            inv_set_q   <= set_of(inv_addr);
            inv_tag_q   <= tag_of(inv_addr);
            inv_line_q  <= line_of(inv_addr);
            inv_state_q <= INV_READ;
          end
        end
        INV_READ: inv_state_q <= INV_WRITE;
        INV_WRITE: begin
          // fill_drop_q is owned by the request state machine below: a signal
          // may only be driven from one always_ff block
          inv_done_q  <= 1'b1;
          inv_state_q <= INV_IDLE;
        end
        default: inv_state_q <= INV_IDLE;
      endcase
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
      fill_drop_q  <= 1'b0;
      victim_cnt_q <= '0;
    end else begin
      // A line that is being filled must not be installed once it has been
      // invalidated; the flag is set in the cycle the invalidation is applied.
      if ((inv_state_q == INV_WRITE) && (inv_line_q == req_line_q) &&
          ((state_q == ST_FILL_REQ) || (state_q == ST_FILL_W) ||
           (state_q == ST_INSTALL))) begin
        fill_drop_q <= 1'b1;
      end

      case (state_q)
        ST_IDLE, ST_RESP: begin
          if (acc) begin
            req_q      <= s_req;
            req_set_q  <= set_of(s_req.addr);
            req_tag_q  <= tag_of(s_req.addr);
            req_beat_q <= beat_of(s_req.addr);
            req_line_q <= line_of(s_req.addr);
            if (cacheable(s_req)) state_q <= ST_TAGWAIT;
            else                  state_q <= ST_BYP_REQ;
          end else if ((state_q == ST_RESP) && s_rsp.valid && s_rsp_ready) begin
            state_q <= ST_IDLE;
          end
        end

        ST_LOOKUP: begin
          // the read is issued in the cycle the state is left
          if (!inv_busy && !walk_busy_q) state_q <= ST_TAGWAIT;
        end

        ST_TAGWAIT: begin
          if (inv_busy || walk_busy_q) begin
            state_q <= ST_LOOKUP;   // the tags may have changed under us
          end else if (hit) begin
            rsp_q.data  <= beat_of_line(dat_rdata[hit_way], req_beat_q);
            rsp_q.warp  <= req_q.warp;
            rsp_q.tag   <= req_q.tag;
            rsp_q.error <= 1'b0;
            state_q     <= ST_RESP;
          end else begin
            fill_beat_q <= '0;
            fill_err_q  <= 1'b0;
            fill_drop_q <= 1'b0;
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
          if (!inv_busy && !walk_busy_q) begin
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

        default: state_q <= ST_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // performance events
  // -------------------------------------------------------------------------
  assign ev_hit    = (state_q == ST_TAGWAIT) && !inv_busy && !walk_busy_q && hit;
  assign ev_miss   = (state_q == ST_TAGWAIT) && !inv_busy && !walk_busy_q && !hit;
  assign ev_inv    = (inv_state_q == INV_WRITE);
  assign ev_fill   = (state_q == ST_INSTALL) && !inv_busy && !walk_busy_q;
  assign ev_bypass = acc && !cacheable(s_req);

endmodule
