`timescale 1ns/1ps
// ----------------------------------------------------------------------------
// gpgpu_fpga_axi_tb.sv -- testbench of gpgpu_fpga_top with the AXI4 backend.
//
// The AVED build fixes MEM_BACKEND_AXI to 1, so this is the configuration that
// is flashed on the Alveo V80.  The GPU testbench covers the behavioural memory
// model, not this path, so without this file the AXI4 master bridge has no
// simulation coverage at all.
//
// The device memory is a flat word array behind an AXI4 slave model, and the
// host is an AXI4-Lite master that drives the register block with the same
// sequence as fpga/xilinx/host/gpgpu_fpga_host.c.
// ----------------------------------------------------------------------------
module gpgpu_fpga_axi_tb;
  import gpu_pkg::*;
  import gpu_config_pkg::*;

  localparam int AP0_BYTES  = 8388608;
  localparam int AP1_BYTES  = 1048576;
  localparam int AP2_BYTES  = 2097152;
  localparam int PHYS_BYTES = AP0_BYTES + AP1_BYTES + AP2_BYTES;
  localparam int PHYS_WORDS = PHYS_BYTES / 4;
  localparam int AXI_ADDR_W = 48;
  localparam int AXI_ID_W   = 4;

  localparam logic [63:0] AP0_BASE = 64'h0000_0000_0000_0000;
  localparam logic [63:0] AP1_BASE = 64'h0000_0001_8000_0000;
  localparam logic [63:0] AP2_BASE = 64'h0000_0000_ffd8_0000;

  // register map, identical to fpga/xilinx/host/gpgpu_fpga_host.h
  localparam logic [15:0] REG_MAGIC       = 16'h000;
  localparam logic [15:0] REG_VERSION     = 16'h004;
  localparam logic [15:0] REG_CAPS0       = 16'h008;
  localparam logic [15:0] REG_CAPS1       = 16'h00C;
  localparam logic [15:0] REG_SCRATCH     = 16'h010;
  localparam logic [15:0] REG_CTRL        = 16'h014;
  localparam logic [15:0] REG_STATUS      = 16'h018;
  localparam logic [15:0] REG_DCR_ADDR    = 16'h01C;
  localparam logic [15:0] REG_DCR_DATA    = 16'h020;
  localparam logic [15:0] REG_PMU_SEL     = 16'h024;
  localparam logic [15:0] REG_PMU_DATA    = 16'h028;
  localparam logic [15:0] REG_CTA_DONE    = 16'h02C;
  localparam logic [15:0] REG_ERR_CODE    = 16'h030;
  localparam logic [15:0] REG_ERR_PC_LO   = 16'h034;
  localparam logic [15:0] REG_ERR_PC_HI   = 16'h038;
  localparam logic [15:0] REG_ERR_INSTR   = 16'h03C;
  localparam logic [15:0] REG_MCYCLE_LO   = 16'h040;
  localparam logic [15:0] REG_MCYCLE_HI   = 16'h044;
  localparam logic [15:0] REG_MINSTRET_LO = 16'h048;
  localparam logic [15:0] REG_MINSTRET_HI = 16'h04C;
  localparam logic [15:0] REG_AP0_BASE_LO = 16'h050;
  localparam logic [15:0] REG_AP0_BASE_HI = 16'h054;
  localparam logic [15:0] REG_AP1_BASE_LO = 16'h060;
  localparam logic [15:0] REG_AP1_BASE_HI = 16'h064;
  localparam logic [15:0] REG_AP2_BASE_LO = 16'h080;
  localparam logic [15:0] REG_AP2_BASE_HI = 16'h084;
  localparam logic [15:0] REG_MEM_ERR_CNT = 16'h078;
  localparam logic [15:0] REG_LAUNCH      = 16'h07C;

  localparam logic [11:0] DCR_STARTUP_ADDR_LO = 12'h010;
  localparam logic [11:0] DCR_STARTUP_ADDR_HI = 12'h011;
  localparam logic [11:0] DCR_KERNEL_ENTRY_LO = 12'h012;
  localparam logic [11:0] DCR_KERNEL_ENTRY_HI = 12'h013;
  localparam logic [11:0] DCR_STARTUP_ARG_LO  = 12'h014;
  localparam logic [11:0] DCR_STARTUP_ARG_HI  = 12'h015;
  localparam logic [11:0] DCR_BLOCK_DIM_X     = 12'h016;
  localparam logic [11:0] DCR_BLOCK_DIM_Y     = 12'h017;
  localparam logic [11:0] DCR_BLOCK_DIM_Z     = 12'h018;
  localparam logic [11:0] DCR_GRID_DIM_X      = 12'h019;
  localparam logic [11:0] DCR_GRID_DIM_Y      = 12'h01A;
  localparam logic [11:0] DCR_GRID_DIM_Z      = 12'h01B;
  localparam logic [11:0] DCR_LMEM_SIZE       = 12'h01C;
  localparam logic [11:0] DCR_BLOCK_SIZE      = 12'h01D;
  localparam logic [11:0] DCR_ENTRY_WARPS     = 12'h024;

  localparam logic [31:0] ST_BUSY      = 32'h0001;
  localparam logic [31:0] ST_HALTED    = 32'h0002;
  localparam logic [31:0] ST_DCR_READY = 32'h0004;

  // -------------------------------------------------------------------------
  // clock and reset
  // -------------------------------------------------------------------------
  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  longint unsigned cycle_count = 64'd0;
  always @(posedge clk) cycle_count <= cycle_count + 64'd1;

  // -------------------------------------------------------------------------
  // DUT
  // -------------------------------------------------------------------------
  logic [15:0] s_axi_awaddr;
  logic [2:0]  s_axi_awprot;
  logic        s_axi_awvalid;
  logic        s_axi_awready;
  logic [31:0] s_axi_wdata;
  logic [3:0]  s_axi_wstrb;
  logic        s_axi_wvalid;
  logic        s_axi_wready;
  logic [1:0]  s_axi_bresp;
  logic        s_axi_bvalid;
  logic        s_axi_bready;
  logic [15:0] s_axi_araddr;
  logic [2:0]  s_axi_arprot;
  logic        s_axi_arvalid;
  logic        s_axi_arready;
  logic [31:0] s_axi_rdata;
  logic [1:0]  s_axi_rresp;
  logic        s_axi_rvalid;
  logic        s_axi_rready;

  logic [AXI_ID_W-1:0]       m_axi_awid;
  logic [AXI_ADDR_W-1:0]     m_axi_awaddr;
  logic [7:0]                m_axi_awlen;
  logic [2:0]                m_axi_awsize;
  logic [1:0]                m_axi_awburst;
  logic                      m_axi_awvalid;
  logic                      m_axi_awready;
  logic [MEM_DATA_WIDTH-1:0] m_axi_wdata;
  logic [MEM_BEAT_BYTES-1:0] m_axi_wstrb;
  logic                      m_axi_wlast;
  logic                      m_axi_wvalid;
  logic                      m_axi_wready;
  logic [AXI_ID_W-1:0]       m_axi_bid;
  logic [1:0]                m_axi_bresp;
  logic                      m_axi_bvalid;
  logic                      m_axi_bready;
  logic [AXI_ID_W-1:0]       m_axi_arid;
  logic [AXI_ADDR_W-1:0]     m_axi_araddr;
  logic [7:0]                m_axi_arlen;
  logic [2:0]                m_axi_arsize;
  logic [1:0]                m_axi_arburst;
  logic                      m_axi_arvalid;
  logic                      m_axi_arready;
  logic [AXI_ID_W-1:0]       m_axi_rid;
  logic [MEM_DATA_WIDTH-1:0] m_axi_rdata;
  logic [1:0]                m_axi_rresp;
  logic                      m_axi_rlast;
  logic                      m_axi_rvalid;
  logic                      m_axi_rready;
  logic [31:0]               mem_err_count;

  gpgpu_fpga_top #(
    .MEM_BACKEND_AXI (1'b1),
    .AP0_BYTES  (AP0_BYTES),
    .AP1_BYTES  (AP1_BYTES),
    .AP2_BYTES  (AP2_BYTES),
    .AXI_ADDR_W (AXI_ADDR_W),
    .AXI_ID_W   (AXI_ID_W)
  ) dut (
    .clk(clk), .rst_n(rst_n),
    .s_axi_awaddr(s_axi_awaddr),   .s_axi_awprot(s_axi_awprot),
    .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata),     .s_axi_wstrb(s_axi_wstrb),
    .s_axi_wvalid(s_axi_wvalid),   .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp),     .s_axi_bvalid(s_axi_bvalid),
    .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr),   .s_axi_arprot(s_axi_arprot),
    .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata),     .s_axi_rresp(s_axi_rresp),
    .s_axi_rvalid(s_axi_rvalid),   .s_axi_rready(s_axi_rready),
    .m_axi_awid(m_axi_awid),       .m_axi_awaddr(m_axi_awaddr),
    .m_axi_awlen(m_axi_awlen),     .m_axi_awsize(m_axi_awsize),
    .m_axi_awburst(m_axi_awburst), .m_axi_awvalid(m_axi_awvalid),
    .m_axi_awready(m_axi_awready),
    .m_axi_wdata(m_axi_wdata),     .m_axi_wstrb(m_axi_wstrb),
    .m_axi_wlast(m_axi_wlast),     .m_axi_wvalid(m_axi_wvalid),
    .m_axi_wready(m_axi_wready),
    .m_axi_bid(m_axi_bid),         .m_axi_bresp(m_axi_bresp),
    .m_axi_bvalid(m_axi_bvalid),   .m_axi_bready(m_axi_bready),
    .m_axi_arid(m_axi_arid),       .m_axi_araddr(m_axi_araddr),
    .m_axi_arlen(m_axi_arlen),     .m_axi_arsize(m_axi_arsize),
    .m_axi_arburst(m_axi_arburst), .m_axi_arvalid(m_axi_arvalid),
    .m_axi_arready(m_axi_arready),
    .m_axi_rid(m_axi_rid),         .m_axi_rdata(m_axi_rdata),
    .m_axi_rresp(m_axi_rresp),     .m_axi_rlast(m_axi_rlast),
    .m_axi_rvalid(m_axi_rvalid),   .m_axi_rready(m_axi_rready),
    .mem_err_count(mem_err_count)
  );

  // -------------------------------------------------------------------------
  // device memory model
  // -------------------------------------------------------------------------
  logic [31:0] mem [0:PHYS_WORDS-1];

  function automatic longint unsigned gpu_to_phys(input longint unsigned a);
    if (a >= AP0_BASE && (a - AP0_BASE) < 64'(AP0_BYTES)) return a - AP0_BASE;
    if (a >= AP1_BASE && (a - AP1_BASE) < 64'(AP1_BYTES))
      return 64'(AP0_BYTES) + (a - AP1_BASE);
    if (a >= AP2_BASE && (a - AP2_BASE) < 64'(AP2_BYTES))
      return 64'(AP0_BYTES) + 64'(AP1_BYTES) + (a - AP2_BASE);
    return 64'hFFFF_FFFF_FFFF_FFFF;
  endfunction

  task automatic mem_put_word(input longint unsigned a, input logic [31:0] d);
    longint unsigned p;
    p = gpu_to_phys(a);
    if (p == 64'hFFFF_FFFF_FFFF_FFFF || (p & 64'd3) != 64'd0 ||
        (p + 64'd4) > 64'(PHYS_BYTES)) begin
      $display("[tb] ERROR: sparse word at %h is outside the device memory", a);
      $finish(1);
    end
    mem[p >> 2] = d;
  endtask

  function automatic logic [31:0] mem_get_word(input longint unsigned a);
    longint unsigned p;
    p = gpu_to_phys(a);
    if (p == 64'hFFFF_FFFF_FFFF_FFFF || (p & 64'd3) != 64'd0 ||
        (p + 64'd4) > 64'(PHYS_BYTES)) return 32'd0;
    return mem[p >> 2];
  endfunction

  // -------------------------------------------------------------------------
  // AXI4 slave: one transaction at a time, INCR, full width
  // -------------------------------------------------------------------------
  localparam logic [1:0] ST_IDLE = 2'd0;
  localparam logic [1:0] ST_DATA = 2'd1;
  localparam logic [1:0] ST_RESP = 2'd2;

  logic [1:0]            wr_st, rd_st;
  logic [AXI_ADDR_W-1:0] wr_addr, rd_addr;
  logic [AXI_ID_W-1:0]   wr_id, rd_id;
  logic [7:0]            wr_len, rd_len;
  logic [7:0]            wr_cnt, rd_cnt;

  assign m_axi_awready = (wr_st == ST_IDLE);
  assign m_axi_wready  = (wr_st == ST_DATA);
  assign m_axi_bvalid  = (wr_st == ST_RESP);
  assign m_axi_bid     = wr_id;
  assign m_axi_bresp   = 2'b00;

  assign m_axi_arready = (rd_st == ST_IDLE);
  assign m_axi_rvalid  = (rd_st == ST_DATA);
  assign m_axi_rid     = rd_id;
  assign m_axi_rresp   = 2'b00;
  assign m_axi_rlast   = (rd_st == ST_DATA) && (rd_cnt == rd_len);

  longint unsigned rd_wa;

  always_comb begin
    m_axi_rdata = '0;
    rd_wa = 64'd0;
    if (rd_st == ST_DATA) begin
      for (int k = 0; k < (MEM_BEAT_BYTES / 4); k++) begin
        rd_wa = (64'(rd_addr) >> 2) + 64'(rd_cnt) * 64'(MEM_BEAT_BYTES / 4) + 64'(k);
        if (rd_wa < 64'(PHYS_WORDS)) m_axi_rdata[k*32 +: 32] = mem[rd_wa];
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wr_st <= ST_IDLE; wr_addr <= '0; wr_id <= '0; wr_len <= '0; wr_cnt <= '0;
      rd_st <= ST_IDLE; rd_addr <= '0; rd_id <= '0; rd_len <= '0; rd_cnt <= '0;
    end else begin
      case (wr_st)
        ST_IDLE: if (m_axi_awvalid) begin
                   wr_addr <= m_axi_awaddr; wr_id <= m_axi_awid;
                   wr_len  <= m_axi_awlen;  wr_cnt <= 8'd0;
                   wr_st   <= ST_DATA;
                 end
        ST_DATA: if (m_axi_wvalid) begin : w_beat
                   longint unsigned ba;
                   logic [4:0] byte_off;
                   for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
                     if (m_axi_wstrb[b]) begin
                       ba = 64'(wr_addr) + 64'(wr_cnt) * 64'(MEM_BEAT_BYTES) + 64'(b);
                       byte_off = 5'(8 * (ba & 64'd3));
                       if ((ba >> 2) < 64'(PHYS_WORDS))
                         mem[ba >> 2][byte_off +: 8] = m_axi_wdata[8*b +: 8];
                     end
                   end
                   if (m_axi_wlast || (wr_cnt == wr_len)) wr_st <= ST_RESP;
                   else                                      wr_cnt <= wr_cnt + 8'd1;
                 end
        ST_RESP: if (m_axi_bready) wr_st <= ST_IDLE;
        default: wr_st <= ST_IDLE;
      endcase

      case (rd_st)
        ST_IDLE: if (m_axi_arvalid) begin
                   rd_addr <= m_axi_araddr; rd_id <= m_axi_arid;
                   rd_len  <= m_axi_arlen;  rd_cnt <= 8'd0;
                   rd_st   <= ST_DATA;
                 end
        ST_DATA: if (m_axi_rready) begin
                   if (rd_cnt == rd_len) rd_st <= ST_IDLE;
                   else                  rd_cnt <= rd_cnt + 8'd1;
                 end
        default: rd_st <= ST_IDLE;
      endcase
    end
  end

  // -------------------------------------------------------------------------
  // AXI4-Lite host
  // -------------------------------------------------------------------------
  // The ready and valid signals are sampled on the falling edge, which is the
  // stable mid-cycle value the following rising edge will act on.
  task automatic reg_write(input logic [15:0] a, input logic [31:0] d);
    bit aw_done, w_done, aw_now, w_now;
    aw_done = 1'b0; w_done = 1'b0;
    @(negedge clk);
    s_axi_awaddr  = a;
    s_axi_awprot  = 3'd0;
    s_axi_awvalid = 1'b1;
    s_axi_wdata   = d;
    s_axi_wstrb   = 4'hF;
    s_axi_wvalid  = 1'b1;
    while (!(aw_done && w_done)) begin
      aw_now = s_axi_awready;
      w_now  = s_axi_wready;
      @(negedge clk);
      if (!aw_done && aw_now) begin s_axi_awvalid = 1'b0; aw_done = 1'b1; end
      if (!w_done  && w_now)  begin s_axi_wvalid  = 1'b0; w_done  = 1'b1; end
    end
    s_axi_bready = 1'b1;
    do @(negedge clk); while (!s_axi_bvalid);
    @(negedge clk);
    s_axi_bready = 1'b0;
  endtask

  task automatic reg_read(input logic [15:0] a, output logic [31:0] d);
    bit done, rdy, v;
    done = 1'b0;
    @(negedge clk);
    s_axi_araddr  = a;
    s_axi_arprot  = 3'd0;
    s_axi_arvalid = 1'b1;
    while (!done) begin
      rdy = s_axi_arready;
      @(negedge clk);
      if (rdy) begin s_axi_arvalid = 1'b0; done = 1'b1; end
    end
    s_axi_rready = 1'b1;
    done = 1'b0;
    while (!done) begin
      v = s_axi_rvalid;
      if (v) d = s_axi_rdata;
      @(negedge clk);
      if (v) done = 1'b1;
    end
    s_axi_rready = 1'b0;
  endtask

  task automatic dcr_write(input logic [11:0] a, input logic [31:0] d);
    logic [31:0] st;
    reg_write(REG_DCR_ADDR, {20'd0, a});
    do reg_read(REG_STATUS, st); while ((st & ST_DCR_READY) == 32'd0);
    reg_write(REG_DCR_DATA, d);
    do reg_read(REG_STATUS, st); while ((st & ST_DCR_READY) == 32'd0);
  endtask

  // -------------------------------------------------------------------------
  // main
  // -------------------------------------------------------------------------
  initial begin
    string image_file, sparse_file, map_file, dump_file, dump2_file;
    longint unsigned entry_addr, kargs_addr, dump_addr, dump2_addr;
    longint unsigned dump_bytes, dump2_bytes, max_cycles;
    int grid_x, grid_y, grid_z, block_x, block_y, block_z;
    int lmem_size, entry_warps;
    int fd;
    longint unsigned sp_a, map_a;
    logic [31:0] sp_d;
    int map_b;
    logic [31:0] status, magic, version, caps0, caps1, scratch;
    logic [31:0] err_code, err_instr, cta_done, mem_err;
    logic [31:0] pc_lo, pc_hi, mcy_lo, mcy_hi, mi_lo, mi_hi;

    image_file = ""; sparse_file = ""; map_file = "";
    dump_file = ""; dump2_file = "";
    entry_addr = 64'd0; kargs_addr = 64'd0;
    grid_x = 1; grid_y = 1; grid_z = 1;
    block_x = 1; block_y = 1; block_z = 1;
    lmem_size = 0; entry_warps = 1;
    dump_addr = 64'd0; dump_bytes = 64'd0;
    dump2_addr = 64'd0; dump2_bytes = 64'd0;
    max_cycles = 64'd4000000;

    if ($value$plusargs("IMAGE=%s", image_file)) begin end
    if ($value$plusargs("SPARSE_IMAGE=%s", sparse_file)) begin end
    if ($value$plusargs("MAPFILE=%s", map_file)) begin end
    if ($value$plusargs("DUMP_FILE=%s", dump_file)) begin end
    if ($value$plusargs("DUMP2_FILE=%s", dump2_file)) begin end
    if ($value$plusargs("ENTRY=%h", entry_addr)) begin end
    if ($value$plusargs("KARGS=%h", kargs_addr)) begin end
    if ($value$plusargs("GRID_X=%d", grid_x)) begin end
    if ($value$plusargs("GRID_Y=%d", grid_y)) begin end
    if ($value$plusargs("GRID_Z=%d", grid_z)) begin end
    if ($value$plusargs("BLOCK_X=%d", block_x)) begin end
    if ($value$plusargs("BLOCK_Y=%d", block_y)) begin end
    if ($value$plusargs("BLOCK_Z=%d", block_z)) begin end
    if ($value$plusargs("LMEM=%d", lmem_size)) begin end
    if ($value$plusargs("ENTRY_WARPS=%d", entry_warps)) begin end
    if ($value$plusargs("DUMP_ADDR=%h", dump_addr)) begin end
    if ($value$plusargs("DUMP_BYTES=%d", dump_bytes)) begin end
    if ($value$plusargs("DUMP2_ADDR=%h", dump2_addr)) begin end
    if ($value$plusargs("DUMP2_BYTES=%d", dump2_bytes)) begin end
    if ($value$plusargs("MAX_CYCLES=%d", max_cycles)) begin end

    for (int i = 0; i < PHYS_WORDS; i++) mem[i] = 32'd0;
    if (image_file != "") $readmemh(image_file, mem);

    if (map_file != "") begin
      fd = $fopen(map_file, "r");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open the map file %s", map_file);
        $finish(1);
      end
      while ($fscanf(fd, "%h %d", map_a, map_b) == 2) begin
        if (gpu_to_phys(map_a) == 64'hFFFF_FFFF_FFFF_FFFF) begin
          $display("[tb] ERROR: the region at %h is inside no aperture", map_a);
          $finish(1);
        end
      end
      $fclose(fd);
    end

    if (sparse_file != "") begin
      fd = $fopen(sparse_file, "r");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open the sparse image %s", sparse_file);
        $finish(1);
      end
      while ($fscanf(fd, "%h %h", sp_a, sp_d) == 2) mem_put_word(sp_a, sp_d);
      $fclose(fd);
    end

    $display("[tb] image=%s entry=%h kargs=%h grid=%0d,%0d,%0d block=%0d,%0d,%0d",
             image_file, entry_addr, kargs_addr, grid_x, grid_y, grid_z,
             block_x, block_y, block_z);

    s_axi_awaddr = '0; s_axi_awprot = '0; s_axi_awvalid = 1'b0;
    s_axi_wdata  = '0; s_axi_wstrb  = '0; s_axi_wvalid  = 1'b0;
    s_axi_bready = 1'b0;
    s_axi_araddr = '0; s_axi_arprot = '0; s_axi_arvalid = 1'b0;
    s_axi_rready = 1'b0;

    repeat (4) @(posedge clk);
    #1 rst_n = 1'b1;
    repeat (4) @(posedge clk);

    reg_read(REG_MAGIC, magic);
    reg_read(REG_VERSION, version);
    reg_read(REG_CAPS0, caps0);
    reg_read(REG_CAPS1, caps1);
    $display("[tb] magic=%h version=%h caps0=%h caps1=%h",
             magic, version, caps0, caps1);
    if (magic !== 32'h47505531) begin
      $display("TB_FAIL the register block does not answer with the GPU magic");
      $finish(1);
    end

    reg_write(REG_SCRATCH, 32'hA5A5F00D);
    reg_read(REG_SCRATCH, scratch);
    if (scratch !== 32'hA5A5F00D) begin
      $display("TB_FAIL scratch wrote A5A5F00D and read %h", scratch);
      $finish(1);
    end

    reg_write(REG_AP0_BASE_LO, AP0_BASE[31:0]);
    reg_write(REG_AP0_BASE_HI, AP0_BASE[63:32]);
    reg_write(REG_AP1_BASE_LO, AP1_BASE[31:0]);
    reg_write(REG_AP1_BASE_HI, AP1_BASE[63:32]);
    reg_write(REG_AP2_BASE_LO, AP2_BASE[31:0]);
    reg_write(REG_AP2_BASE_HI, AP2_BASE[63:32]);

    dcr_write(DCR_STARTUP_ADDR_LO, entry_addr[31:0]);
    dcr_write(DCR_STARTUP_ADDR_HI, entry_addr[63:32]);
    dcr_write(DCR_KERNEL_ENTRY_LO, entry_addr[31:0]);
    dcr_write(DCR_KERNEL_ENTRY_HI, entry_addr[63:32]);
    dcr_write(DCR_STARTUP_ARG_LO,  kargs_addr[31:0]);
    dcr_write(DCR_STARTUP_ARG_HI,  kargs_addr[63:32]);
    dcr_write(DCR_BLOCK_DIM_X,     32'(block_x));
    dcr_write(DCR_BLOCK_DIM_Y,     32'(block_y));
    dcr_write(DCR_BLOCK_DIM_Z,     32'(block_z));
    dcr_write(DCR_GRID_DIM_X,      32'(grid_x));
    dcr_write(DCR_GRID_DIM_Y,      32'(grid_y));
    dcr_write(DCR_GRID_DIM_Z,      32'(grid_z));
    dcr_write(DCR_LMEM_SIZE,       32'(lmem_size));
    dcr_write(DCR_BLOCK_SIZE,      32'd0);
    dcr_write(DCR_ENTRY_WARPS,     32'(entry_warps));

    reg_write(REG_LAUNCH, 32'd1);

    do reg_read(REG_STATUS, status);
    while (((status & ST_BUSY) != 32'd0) && (cycle_count < max_cycles));
    repeat (8) @(posedge clk);

    reg_read(REG_STATUS, status);
    reg_read(REG_ERR_CODE, err_code);
    reg_read(REG_ERR_PC_LO, pc_lo);
    reg_read(REG_ERR_PC_HI, pc_hi);
    reg_read(REG_ERR_INSTR, err_instr);
    reg_read(REG_CTA_DONE, cta_done);
    reg_read(REG_MEM_ERR_CNT, mem_err);
    reg_read(REG_MCYCLE_LO, mcy_lo);
    reg_read(REG_MCYCLE_HI, mcy_hi);
    reg_read(REG_MINSTRET_LO, mi_lo);
    reg_read(REG_MINSTRET_HI, mi_hi);

    if (dump_file != "") begin
      fd = $fopen(dump_file, "w");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open the dump file %s", dump_file);
      end else begin
        for (longint unsigned i = 0; i < (dump_bytes / 64'd4); i++)
          $fdisplay(fd, "%08x", mem_get_word(dump_addr + i * 64'd4));
        $fclose(fd);
      end
    end
    if (dump2_file != "" && dump2_bytes != 64'd0) begin
      fd = $fopen(dump2_file, "w");
      if (fd != 0) begin
        for (longint unsigned i = 0; i < (dump2_bytes / 64'd4); i++)
          $fdisplay(fd, "%08x", mem_get_word(dump2_addr + i * 64'd4));
        $fclose(fd);
      end
    end

    $display("TB_RESULT cycles=%0d busy=%0d halted=%0d err_code=%0d err_pc=%h err_instr=%h cta_done=%0d minstret=%0d mem_errors=%0d sparse_pages=0",
             {mcy_hi, mcy_lo}, status[0], status[1], err_code, {pc_hi, pc_lo},
             err_instr, cta_done, {mi_hi, mi_lo}, mem_err);

    if ((status & ST_HALTED) != 32'd0)
      $display("TB_FAIL halted: err_code=%0d pc=%h instr=%h", err_code,
               {pc_hi, pc_lo}, err_instr);
    else if (cycle_count >= max_cycles)
      $display("TB_FAIL timeout after %0d cycles", cycle_count);
    else if (mem_err != 32'd0)
      $display("TB_FAIL %0d memory accesses inside no aperture", mem_err);
    else
      $display("TB_PASS");

    $finish;
  end
endmodule
