// ----------------------------------------------------------------------------
// gpgpu_devmem.sv -- on-chip device memory backend for the FPGA platform.
//
// Original work for the independent CUDA-compatible GPGPU project.
//
// This is the bring-up replacement for the board DDR.  It gives the GPU a flat
// device memory that the host can load over AXI-Lite, without needing the
// vendor DDR4 controller, the NoC or any board pin.  The production path is
// gpgpu_mem_to_axi4.sv, which speaks the same GPU-side protocol and issues AXI4
// transactions to a real memory controller.
//
// Address map.  Three apertures, mirroring the simulation testbench exactly so
// that a kernel image needs no relocation.  The testbench keeps a flat window
// at address 0 plus a table of sparse 64 KiB pages; a real kernel touches three
// disjoint regions, and each of them becomes one aperture:
//
//   aperture 0: GPU address [ap0_base, ap0_base + AP0_BYTES) -> physical 0
//               the flat window: kernel entry, argument block, device buffers
//   aperture 1: GPU address [ap1_base, ap1_base + AP1_BYTES)
//               -> physical AP0_BYTES
//               the kernel image and the TLS blocks, linked at 0x180000000
//   aperture 2: GPU address [ap2_base, ap2_base + AP2_BYTES)
//               -> physical AP0_BYTES + AP1_BYTES
//               the per-thread stacks, which the software toolchain places at
//               0xffd80000
//
// Anything outside all three apertures is an error: the request is answered with
// rsp.error set, the access is not performed, and err_count is incremented.
// The testbench does the same thing (it counts accesses outside its image), so
// a kernel that runs in simulation runs here unchanged.
//
// The array is a single-port read-first RAM.  Every multi-cycle operation
// (an atomic read-modify-write, a host 32-bit write) holds the port for its
// whole duration, so no other access can interleave between its read and its
// write.  That is what makes the atomics atomic without a separate lock.
//
// Atomics follow sim/verilator/tb/gpu_tb.sv byte for byte, including the
// sign-extension rule for 4-byte accesses and the rule that the response
// carries the beat as it was BEFORE the update.
// ----------------------------------------------------------------------------
module gpgpu_devmem
  import gpu_pkg::*;
  import gpu_config_pkg::*;
#(
  parameter int AP0_BYTES = 8388608,   // 8 MiB
  parameter int AP1_BYTES = 1048576,   // 1 MiB
  parameter int AP2_BYTES = 2097152    // 2 MiB
) (
  input  logic        clk,
  input  logic        rst_n,

  // GPU side: one unified beat port, already arbitrated between the
  // instruction and the data port of gpu_top
  input  mem_req_t    g_req,
  output logic        g_req_ready,
  output mem_rsp_t    g_rsp,
  input  logic        g_rsp_ready,

  // host side: 32-bit access into the physical device memory
  input  logic        h_req_valid,
  output logic        h_req_ready,
  input  logic        h_req_write,
  input  logic [31:0] h_req_off,
  input  logic [31:0] h_req_wdata,
  input  logic [3:0]  h_req_wstrb,
  output logic        h_rsp_valid,
  input  logic        h_rsp_ready,
  output logic [31:0] h_rsp_rdata,

  // apertures
  input  logic [63:0] ap0_base,
  input  logic [63:0] ap1_base,
  input  logic [63:0] ap2_base,

  output logic [31:0] err_count
);

  localparam int BEAT_OFF_W = $clog2(MEM_BEAT_BYTES);
  localparam int PHYS_BYTES = AP0_BYTES + AP1_BYTES + AP2_BYTES;
  localparam int WORDS      = PHYS_BYTES / MEM_BEAT_BYTES;
  localparam int WORD_W     = (WORDS > 1) ? $clog2(WORDS) : 1;

  // -------------------------------------------------------------------------
  // storage
  // -------------------------------------------------------------------------
  // URAM: the device memory is the one array in the design that is far too
  // large for block RAM and far too wide for LUTRAM.  288 KiB per tile, so
  // 4 MiB is 128 tiles of the 463 the device has.
  (* ram_style = "ultra" *) logic [MEM_DATA_WIDTH-1:0] mem [0:WORDS-1];

  logic                      m_en, m_we;
  logic [WORD_W-1:0]         m_addr;
  logic [MEM_BEAT_BYTES-1:0] m_be;
  logic [MEM_DATA_WIDTH-1:0] m_wdata;
  logic [MEM_DATA_WIDTH-1:0] m_rdata;

  // read-first single port: a read in the same cycle as a write to the same
  // address returns the old word, which is what the read-modify-write
  // sequences below rely on
  always_ff @(posedge clk) begin
    if (m_en) begin
      if (m_we) begin
        for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
          if (m_be[b]) mem[m_addr][b*8 +: 8] <= m_wdata[b*8 +: 8];
        end
      end
      m_rdata <= mem[m_addr];
    end
  end

  // -------------------------------------------------------------------------
  // atomic update, identical to the testbench memory model
  // -------------------------------------------------------------------------
  function automatic logic [MEM_DATA_WIDTH-1:0] amo_new_beat(
      input logic [MEM_DATA_WIDTH-1:0]   orig,
      input logic [MEM_DATA_WIDTH-1:0]   wdata,
      input logic [MEM_BEAT_BYTES-1:0]   be,
      input logic [4:0]                  amo_op,
      input logic [63:0]                 data2,
      input logic                        do_write);
    logic [MEM_DATA_WIDTH-1:0] nxt;
    logic [63:0] old_v, new_v, res_v, old_s, new_s;
    int off, size;
    nxt  = orig;
    off  = 0;
    size = 0;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if (be[b]) begin
        if (size == 0) off = b;
        size++;
      end
    end
    if (size == 0) return nxt;
    old_v = '0;
    new_v = '0;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if ((b < size) && (b < 8) && ((off + b) < MEM_BEAT_BYTES)) begin
        old_v[b*8 +: 8] = orig[(off+b)*8 +: 8];
        new_v[b*8 +: 8] = wdata[(off+b)*8 +: 8];
      end
    end
    if (size == 4) begin
      old_s = {{32{old_v[31]}}, old_v[31:0]};
      new_s = {{32{new_v[31]}}, new_v[31:0]};
    end else begin
      old_s = old_v;
      new_s = new_v;
    end
    res_v = old_v;
    case (amo_op)
      AMO_ADD:  res_v = old_v + new_v;
      AMO_SWAP: res_v = new_v;
      AMO_XOR:  res_v = old_v ^ new_v;
      AMO_AND:  res_v = old_v & new_v;
      AMO_OR:   res_v = old_v | new_v;
      AMO_MIN:  res_v = (old_s < new_s) ? old_v : new_v;
      AMO_MAX:  res_v = (old_s > new_s) ? old_v : new_v;
      AMO_MINU: res_v = (old_v < new_v) ? old_v : new_v;
      AMO_MAXU: res_v = (old_v > new_v) ? old_v : new_v;
      AMO_CAS:  res_v = (old_v == data2) ? new_v : old_v;
      AMO_LR:   res_v = old_v;
      AMO_SC:   res_v = new_v;
      default:  res_v = old_v;
    endcase
    if (do_write) begin
      for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
        if ((b < size) && (b < 8) && ((off + b) < MEM_BEAT_BYTES)) begin
          nxt[(off+b)*8 +: 8] = res_v[b*8 +: 8];
        end
      end
    end
    return nxt;
  endfunction

  // host 32-bit write: merge into the beat that was just read
  function automatic logic [MEM_DATA_WIDTH-1:0] host_merge(
      input logic [MEM_DATA_WIDTH-1:0] beat,
      input logic [4:0]                byte_off,
      input logic [31:0]               wdata,
      input logic [3:0]                wstrb);
    logic [MEM_DATA_WIDTH-1:0] n;
    n = beat;
    for (int b = 0; b < 4; b++) begin
      if (wstrb[b]) n[{byte_off, 3'b000} + b*8 +: 8] = wdata[b*8 +: 8];
    end
    return n;
  endfunction

  // -------------------------------------------------------------------------
  // aperture decode
  // -------------------------------------------------------------------------
  logic [63:0] a, off0, off1, off2, phys;
  logic        hit0, hit1, hit2, hit, misaligned;

  always_comb begin
    a         = {16'd0, g_req.addr};
    off0      = a - ap0_base;
    off1      = a - ap1_base;
    off2      = a - ap2_base;
    hit0      = (a >= ap0_base) && (off0 < 64'(AP0_BYTES));
    hit1      = (a >= ap1_base) && (off1 < 64'(AP1_BYTES));
    hit2      = (a >= ap2_base) && (off2 < 64'(AP2_BYTES));
    hit       = hit0 | hit1 | hit2;
    if (hit0)      phys = off0;
    else if (hit1) phys = off1 + 64'(AP0_BYTES);
    else           phys = off2 + 64'(AP0_BYTES) + 64'(AP1_BYTES);
    misaligned = (g_req.addr[BEAT_OFF_W-1:0] != '0);
  end

  // -------------------------------------------------------------------------
  // access sequencer
  // -------------------------------------------------------------------------
  typedef enum logic [1:0] {S_IDLE, S_ISSUE, S_CAP, S_RESP} st_t;
  st_t st_q;

  logic                        q_host, q_write, q_amo;
  logic [4:0]                  q_amo_op;
  logic [63:0]                 q_data2;
  logic [MEM_DATA_WIDTH-1:0]   q_wdata;
  logic [MEM_BEAT_BYTES-1:0]   q_be;
  logic [WARP_W-1:0]           q_warp;
  logic [7:0]                  q_tag;
  logic [WORD_W-1:0]           q_word;
  logic [4:0]                  q_byte;
  logic [31:0]                 q_hwdata;
  logic [3:0]                  q_hwstrb;

  // The host port wins when both are asking.  A running kernel can absorb the
  // delay (its port is a valid/ready handshake), while a host that is loading a
  // kernel image must not be starved by a core that never stops fetching.
  assign h_req_ready = (st_q == S_IDLE);
  assign g_req_ready = (st_q == S_IDLE) && !h_req_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st_q        <= S_IDLE;
      q_host      <= 1'b0;
      q_write     <= 1'b0;
      q_amo       <= 1'b0;
      q_amo_op    <= '0;
      q_data2     <= '0;
      q_wdata     <= '0;
      q_be        <= '0;
      q_warp      <= '0;
      q_tag       <= '0;
      q_word      <= '0;
      q_byte      <= '0;
      q_hwdata    <= '0;
      q_hwstrb    <= '0;
      g_rsp       <= '0;
      h_rsp_valid <= 1'b0;
      h_rsp_rdata <= '0;
      err_count   <= '0;
    end else begin
      case (st_q)
        S_IDLE: begin
          if (g_req.valid) begin
            q_host   <= 1'b0;
            q_write  <= g_req.write;
            q_amo    <= (g_req.attr == MEM_ATTR_AMO);
            q_amo_op <= g_req.amo_op;
            q_data2  <= g_req.data2;
            q_wdata  <= g_req.data;
            q_be     <= g_req.be;
            q_warp   <= g_req.warp;
            q_tag    <= g_req.tag;
            q_word   <= phys[BEAT_OFF_W +: WORD_W];
            if (!hit || misaligned) begin
              g_rsp.valid <= 1'b1;
              g_rsp.data  <= '0;
              g_rsp.warp  <= g_req.warp;
              g_rsp.tag   <= g_req.tag;
              g_rsp.error <= 1'b1;
              err_count   <= err_count + 32'd1;
              st_q        <= S_RESP;
            end else begin
              st_q <= S_ISSUE;
            end
          end else if (h_req_valid) begin
            q_host   <= 1'b1;
            q_write  <= h_req_write;
            q_word   <= h_req_off[BEAT_OFF_W +: WORD_W];
            q_byte   <= h_req_off[BEAT_OFF_W-1:0];
            q_hwdata <= h_req_wdata;
            q_hwstrb <= h_req_wstrb;
            if ((h_req_off >= 32'(PHYS_BYTES)) || (h_req_off[1:0] != 2'b00)) begin
              h_rsp_valid <= 1'b1;
              h_rsp_rdata <= '0;
              st_q        <= S_RESP;
            end else begin
              st_q <= S_ISSUE;
            end
          end
        end

        S_ISSUE: begin
          // the memory access for this state is driven combinationally below
          st_q <= S_CAP;
        end

        S_CAP: begin
          if (q_host) begin
            h_rsp_valid <= 1'b1;
            h_rsp_rdata <= m_rdata[{q_byte, 3'b000} +: 32];
          end else begin
            g_rsp.valid <= 1'b1;
            g_rsp.warp  <= q_warp;
            g_rsp.tag   <= q_tag;
            g_rsp.error <= 1'b0;
            g_rsp.data  <= (q_write && !q_amo) ? '0 : m_rdata;
          end
          st_q <= S_RESP;
        end

        S_RESP: begin
          if (q_host) begin
            if (h_rsp_ready) begin
              h_rsp_valid <= 1'b0;
              st_q        <= S_IDLE;
            end
          end else begin
            if (g_rsp_ready) begin
              g_rsp.valid <= 1'b0;
              st_q        <= S_IDLE;
            end
          end
        end

        default: st_q <= S_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // memory port drive
  // -------------------------------------------------------------------------
  always_comb begin
    m_en    = 1'b0;
    m_we    = 1'b0;
    m_addr  = q_word;
    m_be    = '0;
    m_wdata = '0;
    case (st_q)
      S_ISSUE: begin
        m_en = 1'b1;
        if (!q_host && !q_amo && q_write) begin
          m_we    = 1'b1;
          m_be    = q_be;
          m_wdata = q_wdata;
        end
      end
      S_CAP: begin
        // second half of a read-modify-write.  The port is still ours, so the
        // update cannot be interleaved with another access.
        if (!q_host && q_amo && q_write) begin
          m_en    = 1'b1;
          m_we    = 1'b1;
          m_be    = '1;
          m_wdata = amo_new_beat(m_rdata, q_wdata, q_be, q_amo_op, q_data2, 1'b1);
        end else if (q_host && q_write) begin
          m_en    = 1'b1;
          m_we    = 1'b1;
          m_be    = '1;
          m_wdata = host_merge(m_rdata, q_byte, q_hwdata, q_hwstrb);
        end
      end
      default: ;
    endcase
  end

endmodule
