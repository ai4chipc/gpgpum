// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- CTA barrier unit.
//
// Three services share one unit:
//   barrier  : a warp arrives with a warp count; when that many warps of the
//              same CTA have arrived, all of them are released together.
//   arrive   : asynchronous barrier arrival; the phase is returned and the
//              phase bit toggles when the expected count is reached.
//   wait     : a warp blocks until the phase of its barrier differs from the
//              phase it passes in.
// Releases are issued one warp per cycle through a single release mask.
module gpu_barrier
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [NUM_WARPS-1:0]          warp_active,
  input  logic [NUM_WARPS*WCTA_BITS-1:0] warp_cta,

  input  logic                          req_valid,
  output logic                          req_ready,
  input  logic [1:0]                    req_kind,    // 0 barrier, 1 arrive, 2 wait
  input  logic [WARP_W-1:0]             req_warp,
  input  logic [31:0]                   req_id,
  input  logic [CTA_W-1:0]              req_cta,
  input  logic [XLEN-1:0]               req_count,
  output logic                          req_stall,
  output logic [XLEN-1:0]               req_phase,

  output logic                          rel_valid,
  output logic [WARP_W-1:0]             rel_warp,
  input  logic                          rel_ready
);

  localparam logic [1:0] KIND_BARRIER = 2'd0;
  localparam logic [1:0] KIND_ARRIVE  = 2'd1;
  localparam logic [1:0] KIND_WAIT    = 2'd2;

  logic [NUM_BARRIERS-1:0]  b_valid_q;
  logic [CTA_W-1:0]         b_cta_q   [0:NUM_BARRIERS-1];
  logic [XLEN-1:0]          b_need_q  [0:NUM_BARRIERS-1];
  logic [NUM_WARPS-1:0]     b_arr_q   [0:NUM_BARRIERS-1];
  logic [XLEN-1:0]          b_cnt_q   [0:NUM_BARRIERS-1];
  logic [NUM_BARRIERS-1:0]  b_phase_q;
  logic [NUM_WARPS-1:0]     b_wait_q  [0:NUM_BARRIERS-1];
  logic [NUM_BARRIERS-1:0]  b_wphase_q [0:NUM_BARRIERS-1];
  logic [NUM_WARPS-1:0]     rel_mask_q;

  localparam int BAR_W = (NUM_BARRIERS > 1) ? $clog2(NUM_BARRIERS) : 1;
  logic [BAR_W-1:0] id;
  assign id = req_id[BAR_W-1:0];

  // A slot belongs to one CTA at a time.  When a request arrives for a CTA
  // other than the slot's owner, the slot starts over: the arrivals, the
  // asynchronous count and the parked waits left behind by the previous owner
  // are stale and must not be carried into the new barrier.  Without this the
  // two concurrent groups a CuPBoP kernel runs on one core -- __syncthreads()
  // is vx_barrier(get_local_group_id(), get_num_sub_groups()), so the barrier
  // id is the local group id -- would keep resetting each other's slot.
  logic                 fresh;
  logic [NUM_WARPS-1:0] arr_base;
  logic [XLEN-1:0]      cnt_base;

  assign fresh    = !b_valid_q[id] || (b_cta_q[id] != req_cta);
  assign arr_base = fresh ? '0 : b_arr_q[id];
  assign cnt_base = fresh ? '0 : b_cnt_q[id];

  // arrivals counted for the request
  logic [NUM_WARPS-1:0] arr_next;
  logic [XLEN-1:0]      cnt_next;
  logic [XLEN-1:0]      need;
  logic [XLEN-1:0]      arr_pop;
  logic                 complete;

  // arr_pop is the population count of arr_next.  It is written out as a loop
  // instead of $countones because not every synthesis front end accepts that
  // system function; the result is identical.
  always_comb begin
    arr_next = arr_base | (NUM_WARPS'(1) << req_warp);
    cnt_next = cnt_base + XLEN'(1);
    need     = (req_count == '0) ? XLEN'(1) : req_count;
    arr_pop  = '0;
    for (int i = 0; i < NUM_WARPS; i++) begin
      if (arr_next[i]) arr_pop = arr_pop + XLEN'(1);
    end
    complete = 1'b0;
    if (req_kind == KIND_BARRIER) complete = (arr_pop >= need);
    else                          complete = (cnt_next >= need);
  end

  // An arrival is a single-cycle pulse from the control queue, so it must
  // never be dropped: a barrier that loses an arrival hangs the group.  The
  // unit can always take one, because the only thing the release path shares
  // with the request path is rel_mask_q, and that is combined in rel_mask_next
  // rather than written from two places.
  assign req_ready = 1'b1;
  assign req_phase = {{(XLEN-1){1'b0}}, b_phase_q[id]};
  assign req_stall = (req_kind == KIND_BARRIER) || (req_kind == KIND_WAIT);

  // warps whose async wait is satisfied
  logic [NUM_WARPS-1:0] wait_done;
  always_comb begin
    wait_done = '0;
    for (int i = 0; i < NUM_BARRIERS; i++) begin
      if ((b_wait_q[i] != '0) && (b_phase_q[i] != b_wphase_q[i]))
        wait_done = wait_done | b_wait_q[i];
    end
  end

  // Release mask update.  The bits have to be combined here instead of with
  // several non-blocking assignments to rel_mask_q inside the sequential block,
  // because the last assignment to a signal wins: a release completing in the
  // same cycle as a barrier completion used to overwrite the clear of the warp
  // that had just been released, and that warp was then released a second time.
  // A warp released twice runs ahead of the rest of its group and eventually
  // leaves the kernel loop while its partner is still parked on a barrier.
  logic [NUM_WARPS-1:0] rel_mask_next;
  always_comb begin
    rel_mask_next = rel_mask_q;
    if (wait_done != '0) rel_mask_next = rel_mask_next | wait_done;
    if (req_valid && req_ready && (req_kind == KIND_BARRIER) && complete)
      rel_mask_next = rel_mask_next | arr_next;
    // cleared last, so a release in flight is never resurrected
    if (rel_valid && rel_ready) rel_mask_next[rel_warp] = 1'b0;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      b_valid_q  <= '0;
      b_phase_q  <= '0;
      rel_mask_q <= '0;
      rel_valid  <= 1'b0;
      rel_warp   <= '0;
      for (int i = 0; i < NUM_BARRIERS; i++) begin
        b_cta_q[i]    <= '0;
        b_need_q[i]   <= '0;
        b_arr_q[i]    <= '0;
        b_cnt_q[i]    <= '0;
        b_wait_q[i]   <= '0;
        b_wphase_q[i] <= '0;
      end
    end else begin
      // ---- release ----------------------------------------------------
      rel_mask_q <= rel_mask_next;
      if (rel_valid && rel_ready) rel_valid <= 1'b0;

      if (!rel_valid && (rel_mask_q != '0)) begin
        for (int w = NUM_WARPS-1; w >= 0; w--) begin
          if (rel_mask_q[w]) begin
            rel_valid <= 1'b1;
            rel_warp  <= WARP_W'(w);
          end
        end
      end

      // ---- requests ---------------------------------------------------
      if (req_valid && req_ready) begin
        case (req_kind)
          KIND_BARRIER: begin
            b_valid_q[id] <= 1'b1;
            b_cta_q[id]   <= req_cta;
            b_arr_q[id]   <= arr_next;
            b_need_q[id]  <= req_count;
            if (complete) begin
              b_valid_q[id] <= 1'b0;
              b_arr_q[id]   <= '0;
            end
          end
          KIND_ARRIVE: begin
            b_valid_q[id] <= 1'b1;
            b_cta_q[id]   <= req_cta;
            if (complete) begin
              b_cnt_q[id]   <= '0;
              b_phase_q[id] <= ~b_phase_q[id];
            end else begin
              b_cnt_q[id] <= cnt_next;
            end
          end
          KIND_WAIT: begin
            b_valid_q[id]  <= 1'b1;
            b_cta_q[id]    <= req_cta;
            b_wait_q[id]   <= (fresh ? '0 : b_wait_q[id]) | (NUM_WARPS'(1) << req_warp);
            b_wphase_q[id] <= req_count[0];
          end
          default: ;
        endcase
      end

      // clear satisfied waits
      for (int i = 0; i < NUM_BARRIERS; i++) begin
        if ((b_wait_q[i] != '0) && (b_phase_q[i] != b_wphase_q[i]))
          b_wait_q[i] <= '0;
      end
    end
  end

endmodule
