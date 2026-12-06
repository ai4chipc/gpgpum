// -----------------------------------------------------------------------------
// smoke_top.sv -- minimal registered datapath with a single-port SRAM.
//
// PURPOSE: validate the Yosys + OpenROAD (ORFS) ASIC flow environment end to
// end *before* the GPU RTL exists.  This is NOT part of the GPU design and is
// not a performance reference for the GPU.
//
// Structure:
//   * one 1RW SRAM instance (gpgpu_sram_1rw) that is mapped to a platform SRAM
//     macro when GPGPU_SRAM_MACRO is defined, otherwise to flip-flops;
//   * a small registered datapath (accumulate adder + rotate) so that the
//     critical path is a real combinational path and not a pure wire.
// -----------------------------------------------------------------------------

module smoke_top #(
  parameter int RAM_DEPTH  = 64,
  parameter int RAM_WIDTH  = 32,
  parameter int DATA_WIDTH = 32
) (
  input  wire                   clk,
  input  wire                   rst_n,
  input  wire                   in_valid,
  input  wire                   in_we,
  input  wire [DATA_WIDTH-1:0]  in_data,
  input  wire [7:0]             in_addr,
  output wire                   out_valid,
  output wire [DATA_WIDTH-1:0]  out_data
);

  localparam int ADDR_W = $clog2(RAM_DEPTH);

  // -------------------------------------------------------------------------
  // 1RW SRAM
  // -------------------------------------------------------------------------
  wire [ADDR_W-1:0]   ram_addr  = in_addr[ADDR_W-1:0];
  wire [RAM_WIDTH-1:0] ram_rdata;

  gpgpu_sram_1rw #(
    .DEPTH (RAM_DEPTH),
    .WIDTH (RAM_WIDTH)
  ) u_ram (
    .clk   (clk),
    .ce    (in_valid),
    .we    (in_we),
    .addr  (ram_addr),
    .wdata (in_data[RAM_WIDTH-1:0]),
    .rdata (ram_rdata)
  );

  // -------------------------------------------------------------------------
  // Registered datapath: accumulate the SRAM read-back, plus a rotate stage.
  // -------------------------------------------------------------------------
  reg  [DATA_WIDTH-1:0] acc_q;
  reg  [DATA_WIDTH-1:0] rot_q;
  reg                  valid_q;

  wire [DATA_WIDTH-1:0] ram_rdata_ext = {{(DATA_WIDTH-RAM_WIDTH){1'b0}}, ram_rdata};
  wire [DATA_WIDTH-1:0] sum_d         = acc_q + ram_rdata_ext;
  wire [DATA_WIDTH-1:0] rot_d         = {acc_q[DATA_WIDTH-2:0], acc_q[DATA_WIDTH-1]};

  always @(posedge clk) begin
    if (!rst_n) begin
      acc_q   <= {DATA_WIDTH{1'b0}};
      rot_q   <= {DATA_WIDTH{1'b0}};
      valid_q <= 1'b0;
    end else begin
      valid_q <= in_valid;
      if (in_valid) begin
        acc_q <= sum_d;
        rot_q <= rot_d;
      end
    end
  end

  assign out_data  = acc_q ^ rot_q;
  assign out_valid = valid_q;

endmodule
