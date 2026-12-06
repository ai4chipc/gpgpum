`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// smoke_axi_lite.sv
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// Small AXI4-Lite slave with a register file.  This is the bring-up skeleton of
// the GPU command / status block: the register map (CTRL / STATUS / COUNT /
// HEARTBEAT) is deliberately the same shape as the block that will expose the
// GPU work queues to the host driver.
//
// Written from the AMBA AXI4-Lite protocol description.  No third party code.
// -----------------------------------------------------------------------------
`default_nettype none

module smoke_axi_lite #(
    parameter int unsigned ADDR_W = 12,
    parameter int unsigned DATA_W = 32
) (
    input  wire                  clk,
    input  wire                  rst_n,

    // write address channel
    input  wire  [ADDR_W-1:0]   awaddr,
    input  wire                  awvalid,
    output wire                  awready,

    // write data channel
    input  wire  [DATA_W-1:0]   wdata,
    input  wire  [DATA_W/8-1:0]  wstrb,
    input  wire                  wvalid,
    output wire                  wready,

    // write response channel
    output wire                  bvalid,
    output wire  [1:0]           bresp,
    input  wire                  bready,

    // read address channel
    input  wire  [ADDR_W-1:0]   araddr,
    input  wire                  arvalid,
    output wire                  arready,

    // read data channel
    output wire  [DATA_W-1:0]   rdata,
    output wire  [1:0]           rresp,
    output wire                  rvalid,
    input  wire                  rready
);

  // ------------------------------------------------------------- register map --
  // 0x00 CTRL       RW  bit0 counter enable, bit1 counter clear (level)
  // 0x04 STATUS     RO  [31:16] magic 0x4750 ('GP'), bit0 alive
  // 0x08 COUNT      RO  free running counter
  // 0x0c HEARTBEAT  RO  counter snapshot
  localparam int unsigned REG_CTRL      = 'h0;
  localparam int unsigned REG_STATUS    = 'h4;
  localparam int unsigned REG_COUNT     = 'h8;
  localparam int unsigned REG_HEARTBEAT = 'hc;

  localparam logic [15:0] MAGIC = 16'h4750;

  (* keep = "true" *) logic [31:0] ctrl_reg;
  (* keep = "true" *) logic [31:0] count_reg;
  (* keep = "true" *) logic [31:0] heartbeat_reg;

  wire counter_enable = ctrl_reg[0];
  wire counter_clear  = ctrl_reg[1];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      ctrl_reg      <= 32'd0;
      count_reg     <= 32'd0;
      heartbeat_reg <= 32'd0;
    end else if (counter_clear) begin
      count_reg     <= 32'd0;
      heartbeat_reg <= 32'd0;
    end else begin
      if (counter_enable) count_reg <= count_reg + 32'd1;
      heartbeat_reg <= count_reg;
    end
  end

  function automatic logic [DATA_W-1:0] reg_read(input logic [ADDR_W-1:0] a);
    begin
      case (a[3:0])
        REG_CTRL:      reg_read = ctrl_reg;
        REG_STATUS:    reg_read = {MAGIC, 14'd0, 1'b0, rst_n};
        REG_COUNT:     reg_read = count_reg;
        REG_HEARTBEAT: reg_read = heartbeat_reg;
        default:       reg_read = 32'd0;
      endcase
    end
  endfunction

  // --------------------------------------------------------- write channel --
  logic [ADDR_W-1:0]  awaddr_r;
  logic [DATA_W-1:0]  wdata_r;
  logic [DATA_W/8-1:0] wstrb_r;
  logic               aw_hold;
  logic               w_hold;
  logic               bvalid_r;
  logic [1:0]         bresp_r;

  assign awready = (!aw_hold) && (!bvalid_r);
  assign wready  = (!w_hold)  && (!bvalid_r);
  assign bvalid  = bvalid_r;
  assign bresp   = bresp_r;

  wire aw_fire = awready && awvalid;
  wire w_fire  = wready  && wvalid;
  wire wr_done = (aw_hold || aw_fire) && (w_hold || w_fire);

  logic [ADDR_W-1:0]  eff_addr;
  logic [DATA_W-1:0]  eff_data;
  logic [DATA_W/8-1:0] eff_strb;

  always_comb begin
    eff_addr = aw_fire ? awaddr : awaddr_r;
    eff_data = w_fire  ? wdata  : wdata_r;
    eff_strb = w_fire  ? wstrb  : wstrb_r;
  end

  task automatic do_write(input logic [ADDR_W-1:0]  a,
                          input logic [DATA_W-1:0]  d,
                          input logic [DATA_W/8-1:0] s);
    logic [31:0] val;
    begin
      case (a[3:0])
        REG_CTRL: begin
          val = ctrl_reg;
          for (int i = 0; i < 4; i = i + 1)
            if (s[i]) val[i*8 +: 8] = d[i*8 +: 8];
          ctrl_reg <= val;
        end
        default: ;   // STATUS / COUNT / HEARTBEAT are read only
      endcase
    end
  endtask

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      awaddr_r  <= '0;
      wdata_r   <= '0;
      wstrb_r   <= '0;
      aw_hold   <= 1'b0;
      w_hold    <= 1'b0;
      bvalid_r  <= 1'b0;
      bresp_r   <= 2'b00;
    end else begin
      if (aw_fire) begin
        awaddr_r <= awaddr;
        aw_hold  <= 1'b1;
      end
      if (w_fire) begin
        wdata_r <= wdata;
        wstrb_r <= wstrb;
        w_hold  <= 1'b1;
      end

      if (!bvalid_r) begin
        if (wr_done) begin
          do_write(eff_addr, eff_data, eff_strb);
          bvalid_r <= 1'b1;
          bresp_r  <= 2'b00;
          aw_hold  <= 1'b0;
          w_hold   <= 1'b0;
        end
      end else if (bready) begin
        bvalid_r <= 1'b0;
      end
    end
  end

  // ---------------------------------------------------------- read channel --
  logic [ADDR_W-1:0] araddr_r;
  logic [DATA_W-1:0] rdata_r;
  logic [1:0]        rresp_r;
  logic              rvalid_r;

  assign arready = !rvalid_r;
  assign rvalid  = rvalid_r;
  assign rdata   = rdata_r;
  assign rresp   = rresp_r;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      araddr_r <= '0;
      rdata_r  <= '0;
      rresp_r  <= 2'b00;
      rvalid_r <= 1'b0;
    end else begin
      if (!rvalid_r) begin
        if (arvalid && arready) begin
          araddr_r <= araddr;
          rdata_r  <= reg_read(araddr);
          rresp_r  <= 2'b00;
          rvalid_r <= 1'b1;
        end
      end else if (rready) begin
        rvalid_r <= 1'b0;
      end
    end
  end

endmodule

`default_nettype wire
