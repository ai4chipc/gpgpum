// Copyright (c) 2026 Independent GPGPU Project
// Randomised testbench for the floating-point unit.  Stimulus and expected
// results are produced by tools/refmodel/fpu_ref.py, which rounds once from
// exact rational arithmetic and therefore shares no logic with the RTL.
module gpu_fpu_tb;
  import gpu_pkg::*;
  import gpu_config_pkg::*;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  pkt_t       in_pkt;
  logic       in_valid;
  logic       in_ready;
  logic [2:0] frm;
  wb_t        out_wb;
  logic       out_valid;
  logic       out_ready;
  logic [4:0] out_flags;
  logic       out_flags_valid;
  logic       err_unsupported;

  gpu_fpu dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .in_pkt         (in_pkt),
    .in_valid       (in_valid),
    .in_ready       (in_ready),
    .frm            (frm),
    .out_wb         (out_wb),
    .out_valid      (out_valid),
    .out_ready      (out_ready),
    .out_flags      (out_flags),
    .out_flags_valid(out_flags_valid),
    .err_unsupported(err_unsupported)
  );

  string       stim_path;
  string       out_path;
  int          fd_in;
  int          fd_out;
  int          rc;
  int          n_vec;
  int          timeout;
  int unsigned op_i, dbl_i, rm_i;
  logic [63:0] a [NUM_LANES];
  logic [63:0] b [NUM_LANES];
  logic [63:0] c [NUM_LANES];

  initial begin
    if (!$value$plusargs("STIM=%s", stim_path)) stim_path = "stim.txt";
    if (!$value$plusargs("OUT=%s",  out_path))  out_path  = "out.txt";
    fd_in  = $fopen(stim_path, "r");
    fd_out = $fopen(out_path,  "w");
    if (fd_in == 0 || fd_out == 0) begin
      $display("TB_FAIL: cannot open stimulus or result file");
      $finish;
    end
    in_pkt    = '0;
    in_valid  = 1'b0;
    out_ready = 1'b0;
    frm       = 3'd0;
    repeat (4) @(posedge clk);
    rst_n = 1'b1;
    @(posedge clk);

    n_vec = 0;
    while (!$feof(fd_in)) begin
      rc = $fscanf(fd_in, "%d %d %d", op_i, dbl_i, rm_i);
      if (rc != 3) break;
      for (int i = 0; i < NUM_LANES; i++)
        rc = $fscanf(fd_in, "%h %h %h", a[i], b[i], c[i]);

      in_pkt         = '0;
      in_pkt.op      = op_i[5:0];
      in_pkt.fp_d    = dbl_i[0];
      in_pkt.fu      = FU_FPU;
      in_pkt.warp    = '0;
      in_pkt.slice   = '0;
      in_pkt.tmask   = '1;
      in_pkt.lmask   = '1;
      in_pkt.rd      = 5'd1;
      in_pkt.rd_type = RT_FP;
      in_pkt.rd_used = 1'b1;
      in_pkt.first   = 1'b1;
      in_pkt.last    = 1'b1;
      in_pkt.eop     = 1'b1;
      in_pkt.tag     = 8'd0;
      for (int i = 0; i < NUM_LANES; i++) begin
        in_pkt.src1[i*XLEN +: 64] = a[i];
        in_pkt.src2[i*XLEN +: 64] = b[i];
        in_pkt.src3[i*XLEN +: 64] = c[i];
      end
      frm      = rm_i[2:0];
      in_valid = 1'b1;
      @(posedge clk);
      in_valid = 1'b0;

      timeout = 0;
      while (!out_valid && timeout < 40000) begin
        @(posedge clk);
        timeout++;
      end
      if (!out_valid) begin
        $display("TB_FAIL: timeout at vector %0d", n_vec);
        $finish;
      end
      if (!out_flags_valid || err_unsupported) begin
        $display("TB_FAIL: flag handshake at vector %0d", n_vec);
        $finish;
      end
      for (int i = 0; i < NUM_LANES; i++)
        $fwrite(fd_out, "%016x ", out_wb.data[i*XLEN +: 64]);
      $fwrite(fd_out, "%02x\n", out_flags);

      out_ready = 1'b1;
      @(posedge clk);
      out_ready = 1'b0;
      n_vec++;
    end
    $fclose(fd_in);
    $fclose(fd_out);
    $display("TB_DONE vectors=%0d", n_vec);
    $finish;
  end
endmodule
