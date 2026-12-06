`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// smoke_host_stub.sv
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// Emulates a minimal AXI4-Lite host agent.  It makes the bring-up design
// self contained (no undriven inputs, so the tool chain has nothing to
// complain about) and it exercises the register block during simulation.
//
// In the real GPU platform this role is taken by the AXI-PCIe bridge and the
// host driver; the stub is then simply not instantiated.
// -----------------------------------------------------------------------------
`default_nettype none

module smoke_host_stub #(
    parameter int unsigned ADDR_W = 12,
    parameter int unsigned DATA_W = 32
) (
    input  wire                  clk,
    input  wire                  rst_n,

    output reg  [ADDR_W-1:0]    awaddr,
    output reg                  awvalid,
    input  wire                  awready,

    output reg  [DATA_W-1:0]    wdata,
    output reg  [DATA_W/8-1:0]  wstrb,
    output reg                  wvalid,
    input  wire                  wready,

    input  wire                  bvalid,
    input  wire  [1:0]           bresp,
    output reg                  bready,

    output reg  [ADDR_W-1:0]    araddr,
    output reg                  arvalid,
    input  wire                  arready,

    input  wire  [DATA_W-1:0]    rdata,
    input  wire  [1:0]           rresp,
    input  wire                  rvalid,
    output reg                  rready
);

  localparam logic [31:0] REG_CTRL  = 32'h0000_0000;
  localparam logic [31:0] REG_COUNT = 32'h0000_0008;

  typedef enum logic [2:0] {
    S_WR, S_WR_WAIT, S_WR_B, S_RD, S_RD_WAIT, S_RD_DATA, S_RD_DONE, S_IDLE
  } state_e;

  state_e state;
  logic [15:0] idle_cnt;
  // kept alive on purpose: the board part has no observable output
  (* keep = "true" *) logic [31:0] observed_count;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state          <= S_WR;
      awaddr         <= '0;
      awvalid        <= 1'b0;
      wdata          <= '0;
      wstrb          <= '0;
      wvalid         <= 1'b0;
      bready         <= 1'b0;
      araddr         <= '0;
      arvalid        <= 1'b0;
      rready         <= 1'b0;
      idle_cnt       <= 16'd0;
      observed_count <= 32'd0;
    end else begin
      case (state)
        S_WR: begin
          awaddr  <= REG_CTRL[ADDR_W-1:0];
          wdata   <= 32'h0000_0001;   // enable the counter
          wstrb   <= 4'hf;
          awvalid <= 1'b1;
          wvalid  <= 1'b1;
          state   <= S_WR_WAIT;
        end
        S_WR_WAIT: begin
          if (awready && wready) begin
            awvalid <= 1'b0;
            wvalid  <= 1'b0;
            state   <= S_WR_B;
          end
        end
        S_WR_B: begin
          bready <= 1'b1;
          if (bvalid && bready) begin
            bready <= 1'b0;
            state  <= S_RD;
          end
        end
        S_RD: begin
          araddr  <= REG_COUNT[ADDR_W-1:0];
          arvalid <= 1'b1;
          state   <= S_RD_WAIT;
        end
        S_RD_WAIT: begin
          if (arready) begin
            arvalid <= 1'b0;
            state   <= S_RD_DATA;
          end
        end
        S_RD_DATA: begin
          if (rvalid) begin
            observed_count <= rdata;
            rready         <= 1'b1;
            state          <= S_RD_DONE;
          end
        end
        S_RD_DONE: begin
          rready <= 1'b0;
          idle_cnt <= 16'd0;
          state    <= S_IDLE;
        end
        S_IDLE: begin
          idle_cnt <= idle_cnt + 16'd1;
          if (idle_cnt == 16'd15) begin
            idle_cnt <= 16'd0;
            state    <= S_RD;
          end
        end
        default: state <= S_WR;
      endcase
    end
  end

endmodule

`default_nettype wire
