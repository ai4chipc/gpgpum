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
  input  logic [7:0]                    req_id,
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

  // arrivals counted for the request
  logic [NUM_WARPS-1:0] arr_next;
  logic [XLEN-1:0]      cnt_next;
  logic [XLEN-1:0]      need;
  logic                 complete;

  always_comb begin
    arr_next = b_arr_q[id] | (NUM_WARPS'(1) << req_warp);
    cnt_next = b_cnt_q[id] + XLEN'(1);
    need     = (req_count == '0) ? XLEN'(1) : req_count;
    complete = 1'b0;
    if (req_kind == KIND_BARRIER) complete = (XLEN'($countones(arr_next)) >= need);
    else                          complete = (cnt_next >= need);
  end

  assign req_ready = !rel_valid || rel_ready;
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
      if (rel_valid && rel_ready) begin
        rel_valid <= 1'b0;
        rel_mask_q[rel_warp] <= 1'b0;
      end
      if (wait_done != '0) rel_mask_q <= rel_mask_q | wait_done;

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
            if (!b_valid_q[id] || (b_cta_q[id] != req_cta)) begin
              b_valid_q[id] <= 1'b1;
              b_cta_q[id]   <= req_cta;
              b_arr_q[id]   <= arr_next;
              b_need_q[id]  <= req_count;
            end else begin
              b_arr_q[id] <= arr_next;
            end
            if (complete) begin
              rel_mask_q    <= rel_mask_q | arr_next;
              b_valid_q[id] <= 1'b0;
              b_arr_q[id]   <= '0;
            end
          end
          KIND_ARRIVE: begin
            if (complete) begin
              b_cnt_q[id]   <= '0;
              b_phase_q[id] <= ~b_phase_q[id];
            end else begin
              b_cnt_q[id] <= cnt_next;
            end
          end
          KIND_WAIT: begin
            b_wait_q[id]   <= b_wait_q[id] | (NUM_WARPS'(1) << req_warp);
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
