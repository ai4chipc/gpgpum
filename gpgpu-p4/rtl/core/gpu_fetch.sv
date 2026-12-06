// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- instruction fetch.
//
// Every warp owns a fetch PC, a two-entry instruction buffer and a one-beat
// fetch buffer. The fetch buffer holds the last beat fetched for that warp, so
// sequential instructions that share a beat cost no extra memory traffic.
// The PC is owned here: the issue stage pops entries, and the core redirects
// the PC (activation, branch resolution, join to a parked path) through
// pc_set, which also flushes the warp's instruction buffer.
module gpu_fetch
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [NUM_WARPS-1:0]          warp_active,
  input  logic [NUM_WARPS-1:0]          warp_fetch_en,

  input  logic                          pc_set_valid,
  input  logic [WARP_W-1:0]             pc_set_warp,
  input  logic [XLEN-1:0]               pc_set_pc,

  output logic [NUM_WARPS-1:0]          ibuf_valid,
  output logic [NUM_WARPS*32-1:0]       ibuf_instr,
  output logic [NUM_WARPS*XLEN-1:0]     ibuf_pc,
  input  logic [NUM_WARPS-1:0]          ibuf_pop,

  output mem_req_t                      mem_req,
  input  logic                          mem_req_ready,
  input  mem_rsp_t                      mem_rsp,
  output logic                          mem_rsp_ready
);

  localparam int BEAT_OFF_W = $clog2(MEM_BEAT_BYTES);

  // index of the 32-bit word that holds the instruction at `pc` inside the beat
  function automatic int unsigned beat_word(input logic [XLEN-1:0] pc);
    return int'((pc & XLEN'(MEM_BEAT_BYTES-1)) >> 2);
  endfunction

  logic [XLEN-1:0]  fpc_q   [0:NUM_WARPS-1];
  logic [1:0]       cnt_q   [0:NUM_WARPS-1];
  logic [31:0]      ib_instr_q [0:NUM_WARPS-1][0:1];
  logic [XLEN-1:0]  ib_pc_q    [0:NUM_WARPS-1][0:1];
  logic             fbuf_valid_q [0:NUM_WARPS-1];
  logic [MEM_ADDR_WIDTH-1:0] fbuf_addr_q  [0:NUM_WARPS-1];
  logic [MEM_DATA_WIDTH-1:0] fbuf_data_q [0:NUM_WARPS-1];
  logic [NUM_WARPS-1:0] pend_q;
  logic [NUM_WARPS-1:0] drop_q;
  logic [MEM_ADDR_WIDTH-1:0] pend_addr_q [0:NUM_WARPS-1];

  // registered memory request
  logic             req_valid_q;
  logic [MEM_ADDR_WIDTH-1:0] req_addr_q;
  logic [WARP_W-1:0] req_warp_q;

  assign mem_req.valid  = req_valid_q;
  assign mem_req.addr   = req_addr_q;
  assign mem_req.write  = 1'b0;
  assign mem_req.size   = 8'(MEM_BEAT_BYTES);
  assign mem_req.attr   = MEM_ATTR_FETCH;
  assign mem_req.data   = '0;
  assign mem_req.be     = '0;
  assign mem_req.warp   = req_warp_q;
  assign mem_req.tag    = 8'd0;
  assign mem_req.amo_op = '0;
  assign mem_req.data2  = '0;
  assign mem_rsp_ready  = 1'b1;

  // -------------------------------------------------------------------------
  // response handling
  // -------------------------------------------------------------------------
  logic                  rsp_fire;
  logic [WARP_W-1:0]     rsp_warp;
  assign rsp_fire = mem_rsp.valid && pend_q[mem_rsp.warp];
  assign rsp_warp = mem_rsp.warp;

  // -------------------------------------------------------------------------
  // warp selection (round robin)
  // -------------------------------------------------------------------------
  logic [WARP_W-1:0] rr_q;
  logic [NUM_WARPS-1:0] eligible;
  logic [WARP_W-1:0] sel_warp;
  logic              sel_valid;

  always_comb begin
    for (int w = 0; w < NUM_WARPS; w++) begin
      eligible[w] = warp_active[w] && warp_fetch_en[w] && !pend_q[w] &&
                    (cnt_q[w] != 2'd2) && !(rsp_fire && (rsp_warp == WARP_W'(w)));
    end
    sel_valid = 1'b0;
    sel_warp  = rr_q;
    for (int i = 0; i < NUM_WARPS; i++) begin
      logic [WARP_W-1:0] w;
      w = WARP_W'((int'(rr_q) + i) % NUM_WARPS);
      if (!sel_valid && eligible[w]) begin
        sel_valid = 1'b1;
        sel_warp  = w;
      end
    end
  end

  // -------------------------------------------------------------------------
  // push / pop bookkeeping
  // -------------------------------------------------------------------------
  logic [XLEN-1:0] sel_fpc;
  logic [MEM_ADDR_WIDTH-1:0] sel_beat;
  logic        sel_hit;
  logic        push_req;        // a push happens this cycle
  logic [WARP_W-1:0] push_warp;
  logic [31:0] push_instr;
  logic [XLEN-1:0] push_pc;

  assign sel_fpc  = fpc_q[sel_warp];
  assign sel_beat = sel_fpc[MEM_ADDR_WIDTH-1:0] &
                    ~(MEM_ADDR_WIDTH'(MEM_BEAT_BYTES) - MEM_ADDR_WIDTH'(1));
  assign sel_hit  = fbuf_valid_q[sel_warp] && (fbuf_addr_q[sel_warp] == sel_beat);

  always_comb begin
    push_req   = 1'b0;
    push_warp  = '0;
    push_instr = '0;
    push_pc    = '0;

    if (rsp_fire && !drop_q[rsp_warp]) begin
      // the beat just arrived: deliver the instruction it holds
      push_req   = 1'b1;
      push_warp  = rsp_warp;
      push_pc    = fpc_q[rsp_warp];
      push_instr = mem_rsp.data[beat_word(fpc_q[rsp_warp]) * 32 +: 32];
    end else if (!rsp_fire && sel_valid && sel_hit) begin
      push_req   = 1'b1;
      push_warp  = sel_warp;
      push_pc    = sel_fpc;
      push_instr = fbuf_data_q[sel_warp][beat_word(sel_fpc) * 32 +: 32];
    end
  end

  // a new memory request may be issued when the output register is free
  logic req_slot_free;
  assign req_slot_free = !req_valid_q || mem_req_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rr_q        <= '0;
      pend_q      <= '0;
      drop_q      <= '0;
      req_valid_q <= 1'b0;
      req_addr_q  <= '0;
      req_warp_q  <= '0;
      for (int w = 0; w < NUM_WARPS; w++) begin
        fpc_q[w]       <= '0;
        cnt_q[w]       <= '0;
        fbuf_valid_q[w] <= 1'b0;
        fbuf_addr_q[w]  <= '0;
        fbuf_data_q[w]  <= '0;
        pend_addr_q[w]  <= '0;
        ib_instr_q[w][0] <= '0;
        ib_instr_q[w][1] <= '0;
        ib_pc_q[w][0]    <= '0;
        ib_pc_q[w][1]    <= '0;
      end
    end else begin
      // ---- PC redirect --------------------------------------------------
      if (pc_set_valid) begin
        fpc_q[pc_set_warp] <= pc_set_pc;
        cnt_q[pc_set_warp] <= 2'd0;
        if (pend_q[pc_set_warp]) drop_q[pc_set_warp] <= 1'b1;
      end

      // ---- memory request ----------------------------------------------
      if (req_valid_q && mem_req_ready) req_valid_q <= 1'b0;
      if (!rsp_fire && sel_valid && !sel_hit && req_slot_free) begin
        req_valid_q <= 1'b1;
        req_addr_q  <= sel_beat;
        req_warp_q  <= sel_warp;
        pend_q[sel_warp]   <= 1'b1;
        pend_addr_q[sel_warp] <= sel_beat;
        rr_q <= (sel_warp == WARP_W'(NUM_WARPS-1)) ? '0 : (sel_warp + 1'b1);
      end else if (sel_valid && sel_hit && !rsp_fire) begin
        rr_q <= (sel_warp == WARP_W'(NUM_WARPS-1)) ? '0 : (sel_warp + 1'b1);
      end

      // ---- response -----------------------------------------------------
      if (rsp_fire) begin
        pend_q[rsp_warp] <= 1'b0;
        if (drop_q[rsp_warp]) begin
          drop_q[rsp_warp] <= 1'b0;
        end else begin
          fbuf_valid_q[rsp_warp] <= 1'b1;
          fbuf_addr_q[rsp_warp]  <= pend_addr_q[rsp_warp];
          fbuf_data_q[rsp_warp]  <= mem_rsp.data;
        end
      end

      // ---- instruction buffer ------------------------------------------
      for (int w = 0; w < NUM_WARPS; w++) begin
        logic [1:0] c;
        logic       pop, push;
        pop  = ibuf_pop[w];
        push = push_req && (push_warp == WARP_W'(w));
        c    = cnt_q[w];
        if (pc_set_valid && (pc_set_warp == WARP_W'(w))) begin
          c = 2'd0;
          pop = 1'b0;
          push = 1'b0;
        end
        if (pop) begin
          ib_instr_q[w][0] <= ib_instr_q[w][1];
          ib_pc_q[w][0]    <= ib_pc_q[w][1];
          c = c - 2'd1;
        end
        if (push && (c != 2'd2)) begin
          ib_instr_q[w][c[0]] <= push_instr;
          ib_pc_q[w][c[0]]    <= push_pc;
          c = c + 2'd1;
          fpc_q[w] <= push_pc + XLEN'(4);
        end
        cnt_q[w] <= c;
      end
    end
  end

  // instruction buffer view for the issue stage
  genvar gw;
  generate
    for (gw = 0; gw < NUM_WARPS; gw++) begin : g_view
      assign ibuf_valid[gw] = (cnt_q[gw] != 2'd0);
      assign ibuf_instr[gw*32 +: 32] = ib_instr_q[gw][0];
      assign ibuf_pc[gw*XLEN +: XLEN] = ib_pc_q[gw][0];
    end
  endgenerate

endmodule
