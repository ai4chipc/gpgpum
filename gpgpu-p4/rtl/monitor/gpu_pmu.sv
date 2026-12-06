// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- device level performance monitoring unit.
//
// A bank of 32-bit event counters with an indexed read port.  Every event
// carries an 8-bit increment so that a counter can either count occurrences
// (increment 1) or accumulate a value such as the number of resident warps in
// a cycle.  The counters wrap; the reader is expected to sample them often
// enough, which is what a performance counter is normally used for.
//
// The counters are read through the pmu_sel / pmu_data port of gpu_top.  A
// memory-mapped view for software is left for the host interface; the events
// themselves are architectural state of the device, not of a core, so they
// deliberately do not live in the per-core CSR file.
module gpu_pmu
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int N_EVENTS = 16,
  parameter int SEL_W    = 4
) (
  input  logic                     clk,
  input  logic                     rst_n,
  input  logic                     clear,
  input  logic [N_EVENTS*8-1:0]    ev_inc,
  input  logic [SEL_W-1:0]         sel,
  output logic [31:0]              data
);

  logic [31:0] cnt_q [0:N_EVENTS-1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < N_EVENTS; i++) cnt_q[i] <= 32'd0;
    end else if (clear) begin
      for (int i = 0; i < N_EVENTS; i++) cnt_q[i] <= 32'd0;
    end else begin
      for (int i = 0; i < N_EVENTS; i++) begin
        cnt_q[i] <= cnt_q[i] + {24'd0, ev_inc[i*8 +: 8]};
      end
    end
  end

  always_comb begin
    data = 32'd0;
    for (int i = 0; i < N_EVENTS; i++) begin
      if (SEL_W'(i) == sel) data = cnt_q[i];
    end
  end

endmodule
