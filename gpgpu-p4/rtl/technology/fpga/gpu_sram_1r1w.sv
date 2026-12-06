// ----------------------------------------------------------------------------
// gpu_sram_1r1w.sv -- FPGA (true dual port BRAM inference) mapping.
//
// Selected with -DGPGPU_FPGA_MEM; see gpu_sram_1rw.sv in this directory for
// why the read data register must not carry an asynchronous reset.
//
// The contract is one independent read port and one independent write port.
// Vivado maps that onto a true dual port block RAM, which is a native primitive
// on every Xilinx family this project targets, so unlike the ASIC flow no
// port collapsing is needed here.
//
// Read-during-write to the same address must return the OLD contents.  That is
// the read-first behaviour Vivado infers by default for a true dual port RAM,
// and it is what the non-blocking read in the read-port process produces when
// the write port writes the same address in the same cycle.
// ----------------------------------------------------------------------------
`ifdef GPGPU_FPGA_MEM
module gpu_sram_1r1w #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 256,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  // read port
  input  logic              ren,
  input  logic [ADDR_W-1:0] raddr,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid,
  // write port
  input  logic              wen,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [BE_W-1:0]   wbe,
  input  logic [DATA_W-1:0] wdata
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  // read port: no reset on the array or on the read data register
  always_ff @(posedge clk) begin
    if (ren) rdata <= mem[raddr];
  end

  // write port
  always_ff @(posedge clk) begin
    if (wen) begin
      for (int b = 0; b < BE_W; b++) begin
        if (wbe[b]) mem[waddr][b*8 +: 8] <= wdata[b*8 +: 8];
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rvalid <= 1'b0;
    else        rvalid <= ren;
  end

endmodule
`endif
