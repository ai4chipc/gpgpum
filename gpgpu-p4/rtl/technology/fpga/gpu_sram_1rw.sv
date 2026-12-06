// ----------------------------------------------------------------------------
// gpu_sram_1rw.sv -- FPGA (BRAM / LUTRAM inference) mapping of the 1RW wrapper.
//
// Selected with -DGPGPU_FPGA_MEM.  Without that define this file is empty and
// rtl/technology/generic/gpu_sram_1rw.sv provides the behavioural array, so the
// simulation, ASIC and FPGA flows elaborate the same RTL and differ only in the
// memory primitive.
//
// Why this file exists.  The generic model resets rdata in the same
// always_ff as the array:
//
//   always_ff @(posedge clk or negedge rst_n)
//     if (!rst_n) begin rvalid <= 0; rdata <= '0; end
//     else begin rvalid <= en & ~we; if (en) rdata <= mem[addr]; ... end
//
// An asynchronous reset on the read data register is not something a Xilinx
// block RAM or URAM can implement, so Vivado cannot map that coding style onto
// a RAM primitive and falls back to fabric registers or distributed logic.  For
// a register file of 32 banks that is the difference between a handful of RAM
// tiles and tens of thousands of flip-flops.
//
// The contract of the wrapper does not require rdata to be reset: rdata is only
// meaningful in the cycle flagged by rvalid, and every user in this project
// (gpu_regfile_lane, gpu_cache_tag, gpu_cache_data) either gates on rvalid or
// keeps its own hold register that is loaded only when a read was issued.  So
// the storage array and the read data register are left without a reset, which
// is exactly the shape Vivado infers a RAM from.
//
// No ram_style attribute is set on purpose.  The arrays this wrapper serves
// range from 32x64 (one register file bank, where distributed LUTRAM is the
// right answer) to 256x512 (the L2 data array, where block RAM is the right
// answer).  Letting Vivado choose per instance avoids wasting block RAM tiles
// on arrays that fit in LUTRAM.  The one array that must be URAM -- the device
// memory of the FPGA platform -- is a separate module that sets the attribute
// itself (fpga/xilinx/rtl/gpgpu_devmem.sv).
//
// Read-during-write to the same address returns the OLD contents, which is what
// the non-blocking read in the same always_ff as the write gives, and what
// Vivado's default read-first RAM mapping gives as well.
// ----------------------------------------------------------------------------
`ifdef GPGPU_FPGA_MEM
module gpu_sram_1rw #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              en,
  input  logic              we,
  input  logic [ADDR_W-1:0] addr,
  input  logic [BE_W-1:0]   be,
  input  logic [DATA_W-1:0] wdata,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  // storage and read data register: no reset, so this is a RAM template
  always_ff @(posedge clk) begin
    if (en) begin
      if (we) begin
        for (int b = 0; b < BE_W; b++) begin
          if (be[b]) mem[addr][b*8 +: 8] <= wdata[b*8 +: 8];
        end
      end
      rdata <= mem[addr];
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rvalid <= 1'b0;
    else        rvalid <= en & ~we;
  end

endmodule
`endif
