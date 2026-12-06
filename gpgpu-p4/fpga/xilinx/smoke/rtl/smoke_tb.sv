// -----------------------------------------------------------------------------
// smoke_tb.sv -- functional check of the AXI-Lite register block.
//
// Original work for the independent CUDA-compatible GPGPU project.
// Simulation only (xsim); not part of the synthesised design.
//
// Handshake discipline: signals are driven on the falling edge and sampled on
// the falling edge, so the sampled value is the one that was valid during the
// preceding rising edge (the AXI transfer edge).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module smoke_tb;

  localparam int unsigned ADDR_W = 12;
  localparam int unsigned DATA_W = 32;

  logic clk = 1'b0;
  logic rst_n = 1'b0;

  always #2.5 clk = ~clk;   // 200 MHz

  logic [ADDR_W-1:0]  awaddr;
  logic                awvalid;
  logic                awready;
  logic [DATA_W-1:0]  wdata;
  logic [DATA_W/8-1:0] wstrb;
  logic                wvalid;
  logic                wready;
  logic                bvalid;
  logic [1:0]          bresp;
  logic                bready;
  logic [ADDR_W-1:0]  araddr;
  logic                arvalid;
  logic                arready;
  logic [DATA_W-1:0]  rdata;
  logic [1:0]          rresp;
  logic                rvalid;
  logic                rready;

  smoke_axi_lite #(
      .ADDR_W(ADDR_W),
      .DATA_W(DATA_W)
  ) dut (
      .clk     (clk),
      .rst_n   (rst_n),
      .awaddr  (awaddr),
      .awvalid (awvalid),
      .awready (awready),
      .wdata   (wdata),
      .wstrb   (wstrb),
      .wvalid  (wvalid),
      .wready  (wready),
      .bvalid  (bvalid),
      .bresp   (bresp),
      .bready  (bready),
      .araddr  (araddr),
      .arvalid (arvalid),
      .arready (arready),
      .rdata   (rdata),
      .rresp   (rresp),
      .rvalid  (rvalid),
      .rready  (rready)
  );

  logic [DATA_W-1:0] rd_data;
  int errors = 0;

  task automatic axi_write(input logic [ADDR_W-1:0] a, input logic [DATA_W-1:0] d);
    begin
      @(negedge clk);
      awaddr  = a;
      wdata   = d;
      wstrb   = 4'hf;
      awvalid = 1'b1;
      wvalid  = 1'b1;
      // the transfer happens at the next rising edge
      @(negedge clk);
      awvalid = 1'b0;
      wvalid  = 1'b0;
      // the slave has no wait states, so bvalid is already asserted here
      bready  = 1'b1;
      // the response is consumed at the following rising edge
      @(negedge clk);
      bready  = 1'b0;
    end
  endtask

  task automatic axi_read(input logic [ADDR_W-1:0] a, output logic [DATA_W-1:0] d);
    begin
      @(negedge clk);
      araddr  = a;
      arvalid = 1'b1;
      rready  = 1'b0;
      // the address is accepted at the next rising edge
      @(negedge clk);
      arvalid = 1'b0;
      // rvalid is already asserted and rdata is valid
      d      = rdata;
      rready = 1'b1;
      // the read data is consumed at the following rising edge
      @(negedge clk);
      rready = 1'b0;
    end
  endtask

  initial begin
    awaddr = '0; awvalid = 1'b0; wdata = '0; wstrb = '0; wvalid = 1'b0;
    bready = 1'b0; araddr = '0; arvalid = 1'b0; rready = 1'b0;

    repeat (5) @(negedge clk);
    rst_n = 1'b1;
    repeat (5) @(negedge clk);

    // status must report the magic and the alive bit
    axi_read(12'h4, rd_data);
    if (rd_data[31:16] !== 16'h4750) begin
      $display("FAIL: status magic = %h", rd_data[31:16]);
      errors = errors + 1;
    end
    if (rd_data[0] !== 1'b1) begin
      $display("FAIL: status alive bit is not set");
      errors = errors + 1;
    end

    // the counter must stay at zero while it is disabled
    repeat (20) @(negedge clk);
    axi_read(12'h8, rd_data);
    if (rd_data !== 32'd0) begin
      $display("FAIL: counter advanced while disabled (%0d)", rd_data);
      errors = errors + 1;
    end

    // enable the counter and check that it advances
    axi_write(12'h0, 32'h0000_0001);
    repeat (50) @(negedge clk);
    axi_read(12'h8, rd_data);
    if (rd_data == 32'd0) begin
      $display("FAIL: counter did not advance");
      errors = errors + 1;
    end else begin
      $display("INFO: counter = %0d", rd_data);
    end

    // clear the counter
    axi_write(12'h0, 32'h0000_0003);
    repeat (5) @(negedge clk);
    axi_read(12'h8, rd_data);
    if (rd_data !== 32'd0) begin
      $display("FAIL: counter clear did not work (%0d)", rd_data);
      errors = errors + 1;
    end

    if (errors == 0) begin
      $display("SMOKE_TB_PASS");
    end else begin
      $display("SMOKE_TB_FAIL errors=%0d", errors);
    end
    $finish;
  end

endmodule

`default_nettype wire
