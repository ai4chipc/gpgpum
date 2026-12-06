// Copyright (c) 2026 Independent GPGPU Project
// Simulation testbench: behavioural memory model, DCR programming and launch.
//
// The testbench owns everything that is not part of the design under test:
//   * a flat 16 MiB memory image loaded from a hex file, plus a sparse page
//     table for addresses above it (the pinned software links at 0x180000000)
//   * one-cycle responders for the instruction and data ports
//   * atomic read-modify-write for MEM_ATTR_AMO requests
//   * DCR programming, launch, timeout supervision and result dumping
//
// Plusargs:
//   +IMAGE=<file>      flat memory image (32-bit words, @addr directives allowed)
//   +SPARSE_IMAGE=<file> sparse image: one "<64-bit addr hex> <32-bit word hex>"
//                      record per line, absolute addresses, may target any page
//   +MAP_ADDR=<hex> +MAP_BYTES=<dec>  device buffer that the host allocated:
//                      its pages are mapped before the kernel starts
//   +MAPFILE=<file>    one "<hex addr> <dec bytes>" region per line; every page
//                      of every region is mapped (and zeroed) before the kernel
//                      starts. A real kernel needs several disjoint regions (the
//                      per-thread stacks, the TLS blocks, ...), which the single
//                      MAP_ADDR/MAP_BYTES pair cannot express.
//   +DUMP_FILE=<file>  dump DUMP_BYTES bytes at DUMP_ADDR after the kernel ends
//   +DUMP_ADDR=<hex>   default 0x30000, may be any mapped 64-bit address
//   +DUMP_BYTES=<dec>  default 256
//   +DUMP2_FILE=<file> +DUMP2_ADDR=<hex> +DUMP2_BYTES=<dec>
//                      a second, independent result window (used to read the
//                      exit-code mailbox the kernel writes in _Exit)
//   +MAX_CYCLES=<dec>  default 2000000
//   +GRID_X= +GRID_Y= +GRID_Z=<dec>    grid dimensions, default 1,1,1
//   +BLOCK_X= +BLOCK_Y= +BLOCK_Z=<dec> block dimensions, default 32,1,1
//   +ENTRY=<hex>       kernel entry address, default 0x10000
//   +KARGS=<hex>       kernel argument pointer, default 0x20000
//   +LMEM=<dec>        local memory size per CTA, default 0
//   +ENTRY_WARPS=<dec>  warps a CTA enters with; 0 (the default) means one warp
//                      per 32 threads of the block, 1 is what a CuPBoP kernel
//                      built without KMU_ENABLE needs because vx_start.S brings
//                      the other warps up itself with vx_wspawn
//   +TRACE_MEM         print every memory transaction
//   +TRACE_ISSUE       print every issued instruction
//   +TRACE_CTRL        print every applied control record and the warp state
//   +TRACE_FU          print every packet accepted by a functional unit
//   +TRACE_WB          print every register-file write
//   +TRACE_RF          print the collector pipeline and register-file reads
//   +TRACE_BAR         print every barrier request and release
//   +TRACE_WARP        print, once per cycle inside a cycle window, everything
//                      that can stop one warp from issuing (fetch, scoreboard,
//                      operand collector, control queue); needs +WDBG_WARP and
//                      optionally +WDBG_FROM / +WDBG_TO
`timescale 1ns/1ps

module gpu_tb;
  import gpu_pkg::*;
  import gpu_config_pkg::*;

  // -------------------------------------------------------------------------
  // parameters
  // -------------------------------------------------------------------------
  localparam int MEM_WORDS  = 1 << 22;          // 16 MiB, 32-bit words
  localparam int BEAT_WORDS = MEM_BEAT_BYTES / 4;
  localparam int MEM_BYTES  = MEM_WORDS * 4;

  // DCR addresses -- must match rtl/control/gpu_cta_dispatch.sv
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
  localparam logic [11:0] DCR_ENTRY_WARPS      = 12'h024;

  // -------------------------------------------------------------------------
  // clock and reset
  // -------------------------------------------------------------------------
  logic clk   = 1'b0;
  logic rst_n = 1'b0;
  always #5 clk = ~clk;

  // -------------------------------------------------------------------------
  // DUT
  // -------------------------------------------------------------------------
  logic [CORE_W-1:0] core_id = '0;

  logic        dcr_valid = 1'b0;
  logic        dcr_ready;
  logic [11:0] dcr_addr  = '0;
  logic [31:0] dcr_data  = '0;

  logic        launch_valid = 1'b0;
  logic        launch_ready;
  logic        busy;
  logic [31:0] cta_done_count;

  mem_req_t    ifetch_req;
  logic        ifetch_req_ready;
  mem_rsp_t    ifetch_rsp;
  logic        ifetch_rsp_ready;

  mem_req_t    dmem_req;
  logic        dmem_req_ready;
  mem_rsp_t    dmem_rsp;
  logic        dmem_rsp_ready;

  logic        halted;
  logic [31:0] err_code, err_instr;
  logic [XLEN-1:0] err_pc;
  logic [63:0] mcycle, minstret;

  logic [3:0]  pmu_sel   = 4'd0;
  logic        pmu_clear = 1'b0;
  logic [31:0] pmu_data;

  // event names, in the order of the pmu_sel indices of rtl/top/gpu_top.sv
  function automatic string pmu_name(input logic [3:0] i);
    case (i)
      4'd0:    return "cycles";
      4'd1:    return "idle_cycles";
      4'd2:    return "warp_occupancy";
      4'd3:    return "l1i_hit";
      4'd4:    return "l1i_miss";
      4'd5:    return "l1d_hit";
      4'd6:    return "l1d_miss";
      4'd7:    return "l1_invalidation";
      4'd8:    return "l1_fill";
      4'd9:    return "l2_hit";
      4'd10:   return "l2_miss";
      4'd11:   return "l2_fill";
      4'd12:   return "l2_store";
      4'd13:   return "mem_read";
      4'd14:   return "mem_write";
      4'd15:   return "bypass";
      default: return "unknown";
    endcase
  endfunction

  gpu_top dut (
    .clk(clk), .rst_n(rst_n), .core_id(core_id),
    .dcr_valid(dcr_valid), .dcr_ready(dcr_ready), .dcr_addr(dcr_addr), .dcr_data(dcr_data),
    .launch_valid(launch_valid), .launch_ready(launch_ready),
    .busy(busy), .cta_done_count(cta_done_count),
    .ifetch_req(ifetch_req), .ifetch_req_ready(ifetch_req_ready),
    .ifetch_rsp(ifetch_rsp), .ifetch_rsp_ready(ifetch_rsp_ready),
    .dmem_req(dmem_req), .dmem_req_ready(dmem_req_ready),
    .dmem_rsp(dmem_rsp), .dmem_rsp_ready(dmem_rsp_ready),
    .halted(halted), .err_code(err_code), .err_pc(err_pc), .err_instr(err_instr),
    .mcycle(mcycle), .minstret(minstret),
    .pmu_sel(pmu_sel), .pmu_clear(pmu_clear), .pmu_data(pmu_data)
  );

  // -------------------------------------------------------------------------
  // memory image
  // -------------------------------------------------------------------------
  logic [31:0] mem [0:MEM_WORDS-1];

  // -------------------------------------------------------------------------
  // sparse page table for addresses outside the flat window
  // -------------------------------------------------------------------------
  localparam int SP_PAGE_SHIFT = 16;                     // 64 KiB pages
  localparam int SP_PAGE_WORDS = 1 << (SP_PAGE_SHIFT - 2);
  localparam int SP_NUM_PAGES  = 256;

  logic [31:0] sp_data [0:SP_NUM_PAGES-1][0:SP_PAGE_WORDS-1];
  logic [63:0] sp_tag  [0:SP_NUM_PAGES-1];
  logic        sp_used [0:SP_NUM_PAGES-1];
  int unsigned sp_pages = 0;
  int unsigned mem_errors = 0;

  // one-entry lookup cache: consecutive accesses almost always hit the page
  // that was touched last, so the linear scan runs once per burst
  logic [63:0] sp_cache_tag = 64'hFFFF_FFFF_FFFF_FFFF;
  int          sp_cache_idx = -1;

  function automatic int sp_find(input logic [63:0] page);
    if ((sp_cache_idx >= 0) && (sp_cache_tag == page)) return sp_cache_idx;
    for (int i = 0; i < SP_NUM_PAGES; i++) begin
      if (sp_used[i] && (sp_tag[i] == page)) begin
        sp_cache_tag = page;
        sp_cache_idx = i;
        return i;
      end
    end
    return -1;
  endfunction

  // find or allocate the page holding "page"; -1 when the table is exhausted
  function automatic int sp_touch(input logic [63:0] page);
    int idx;
    idx = sp_find(page);
    if (idx >= 0) return idx;
    if (sp_pages >= SP_NUM_PAGES) return -1;
    idx = int'(sp_pages);
    sp_used[idx] = 1'b1;
    sp_tag[idx]  = page;
    for (int i = 0; i < SP_PAGE_WORDS; i++) sp_data[idx][i] = 32'd0;
    sp_pages = sp_pages + 1;
    sp_cache_tag = page;
    sp_cache_idx = idx;
    return idx;
  endfunction

  // true when the 32-bit word at addr is backed by storage
  function automatic logic mem_mapped(input logic [63:0] addr);
    if (addr < 64'(MEM_BYTES)) return 1'b1;
    return (sp_find(addr >> SP_PAGE_SHIFT) >= 0);
  endfunction

  function automatic logic [31:0] mem_get_word(input logic [63:0] addr);
    int pg;
    if (addr < 64'(MEM_BYTES)) return mem[int'(addr >> 2)];
    pg = sp_find(addr >> SP_PAGE_SHIFT);
    if (pg < 0) return 32'd0;
    return sp_data[pg][int'((addr >> 2) & 64'(SP_PAGE_WORDS - 1))];
  endfunction

  // a void function rather than a task: mem_amo is a function and may not
  // call a task
  function automatic void mem_put_word(input logic [63:0] addr, input logic [31:0] d);
    int pg;
    if (addr < 64'(MEM_BYTES)) begin
      mem[int'(addr >> 2)] = d;
      return;
    end
    pg = sp_touch(addr >> SP_PAGE_SHIFT);
    if (pg < 0) begin
      mem_errors++;
      return;
    end
    sp_data[pg][int'((addr >> 2) & 64'(SP_PAGE_WORDS - 1))] = d;
  endfunction

  function automatic logic [MEM_DATA_WIDTH-1:0] mem_read_beat(input logic [MEM_ADDR_WIDTH-1:0] addr);
    logic [MEM_DATA_WIDTH-1:0] d;
    d = '0;
    for (int w = 0; w < BEAT_WORDS; w++)
      d[w*32 +: 32] = mem_get_word(64'(addr) + 64'(w*4));
    return d;
  endfunction

  task automatic mem_write_beat(
      input logic [MEM_ADDR_WIDTH-1:0]  addr,
      input logic [MEM_DATA_WIDTH-1:0]  data,
      input logic [MEM_BEAT_BYTES-1:0]  be);
    logic [63:0] a;
    logic [31:0] cur;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if (be[b]) begin
        a   = 64'(addr) + 64'(b);
        cur = mem_get_word({a[63:2], 2'b00});
        cur[(a[1:0])*8 +: 8] = data[b*8 +: 8];
        mem_put_word({a[63:2], 2'b00}, cur);
      end
    end
  endtask

  // atomic read-modify-write; returns the beat as it was before the update
  function automatic logic [MEM_DATA_WIDTH-1:0] mem_amo(
      input logic [MEM_ADDR_WIDTH-1:0]  addr,
      input logic [MEM_DATA_WIDTH-1:0]  wdata,
      input logic [MEM_BEAT_BYTES-1:0]  be,
      input logic [4:0]                 amo_op,
      input logic [63:0]                data2,
      input logic                       do_write);
    logic [MEM_DATA_WIDTH-1:0] old;
    logic [MEM_DATA_WIDTH-1:0] orig;
    logic [63:0] old_v;
    logic [63:0] new_v;
    logic [63:0] res_v;
    logic [63:0] old_s;
    logic [63:0] new_s;
    int off;
    int size;
    orig = mem_read_beat(addr);
    old  = orig;
    off  = 0;
    size = 0;
    for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
      if (be[b]) begin
        if (size == 0) off = b;
        size++;
      end
    end
    if (size == 0) return orig;
    old_v = '0;
    new_v = '0;
    for (int b = 0; b < size; b++) begin
      old_v[b*8 +: 8] = old[(off+b)*8 +: 8];
      new_v[b*8 +: 8] = wdata[(off+b)*8 +: 8];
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
      logic [63:0] a;
      logic [31:0] cur;
      for (int b = 0; b < size; b++) old[(off+b)*8 +: 8] = res_v[b*8 +: 8];
      for (int b = 0; b < MEM_BEAT_BYTES; b++) begin
        if (be[b]) begin
          a   = 64'(addr) + 64'(b);
          cur = mem_get_word({a[63:2], 2'b00});
          cur[(a[1:0])*8 +: 8] = old[b*8 +: 8];
          mem_put_word({a[63:2], 2'b00}, cur);
        end
      end
    end
    return orig;
  endfunction

  // -------------------------------------------------------------------------
  // instruction port responder (one-cycle latency, one request in flight)
  // -------------------------------------------------------------------------
  logic        trace_mem = 1'b0;
  logic        trace_issue = 1'b0;
  logic        trace_ctrl = 1'b0;
  logic        trace_fu = 1'b0;
  logic        trace_wb = 1'b0;
  logic        trace_rf = 1'b0;
  logic        trace_csr = 1'b0;
  logic        trace_csrpkt = 1'b0;
  logic        trace_bar = 1'b0;
  logic        trace_warp = 1'b0;
  int          wdbg_warp = 0;
  int unsigned wdbg_from = 0;
  int unsigned wdbg_to   = 0;

  assign ifetch_req_ready = 1'b1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifetch_rsp <= '0;
    end else begin
      ifetch_rsp <= '0;
      if (ifetch_req.valid && ifetch_req_ready) begin
        ifetch_rsp.valid <= 1'b1;
        ifetch_rsp.warp  <= ifetch_req.warp;
        ifetch_rsp.tag   <= ifetch_req.tag;
        ifetch_rsp.error <= 1'b0;
        ifetch_rsp.data  <= mem_read_beat(ifetch_req.addr);
        if (!mem_mapped(64'(ifetch_req.addr))) begin
          mem_errors++;
          ifetch_rsp.error <= 1'b1;
          $display("[%0t] ERROR: instruction fetch outside the image, addr=%h", $time, ifetch_req.addr);
        end
        if (trace_mem)
          $display("[%0t] IFETCH  addr=%h warp=%0d", $time, ifetch_req.addr, ifetch_req.warp);
      end
    end
  end

  // -------------------------------------------------------------------------
  // data port responder
  // -------------------------------------------------------------------------
  assign dmem_req_ready = 1'b1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      dmem_rsp <= '0;
    end else begin
      dmem_rsp <= '0;
      if (dmem_req.valid && dmem_req_ready) begin
        dmem_rsp.valid <= 1'b1;
        dmem_rsp.warp  <= dmem_req.warp;
        dmem_rsp.tag   <= dmem_req.tag;
        dmem_rsp.error <= 1'b0;
        if (!mem_mapped(64'(dmem_req.addr))) begin
          mem_errors++;
          dmem_rsp.error <= 1'b1;
          dmem_rsp.data  <= '0;
          $display("[%0t] ERROR: data access outside the image, addr=%h", $time, dmem_req.addr);
        end else if (dmem_req.attr == MEM_ATTR_AMO) begin
          dmem_rsp.data <= mem_amo(dmem_req.addr, dmem_req.data, dmem_req.be,
                                   dmem_req.amo_op, dmem_req.data2, dmem_req.write);
        end else if (dmem_req.write) begin
          mem_write_beat(dmem_req.addr, dmem_req.data, dmem_req.be);
          dmem_rsp.data <= '0;
        end else begin
          dmem_rsp.data <= mem_read_beat(dmem_req.addr);
        end
        if (trace_mem)
          $display("[%0t] DMEM    addr=%h wr=%0d be=%h attr=%0d amo=%0d warp=%0d tag=%0d",
                   $time, dmem_req.addr, dmem_req.write, dmem_req.be, dmem_req.attr,
                   dmem_req.amo_op, dmem_req.warp, dmem_req.tag);
      end
    end
  end

  // -------------------------------------------------------------------------
  // stimulus
  // -------------------------------------------------------------------------
  string       image_file;
  string       sparse_file;
  string       dump_file;
  logic [63:0] dump_addr;
  int unsigned dump_bytes;
  logic [63:0] sparse_a;
  logic [31:0] sparse_d;
  int unsigned sparse_words;
  logic [63:0] map_addr;
  int unsigned map_bytes;
  string       map_file;
  logic [63:0] map_f_addr;
  int unsigned map_f_bytes;
  int unsigned map_f_regions;
  int          map_fd;
  string       dump2_file;
  logic [63:0] dump2_addr;
  int unsigned dump2_bytes;
  int unsigned max_cycles;
  int unsigned grid_x, grid_y, grid_z;
  int unsigned block_x, block_y, block_z;
  logic [63:0] entry_addr;
  logic [63:0] kargs_addr;
  int unsigned lmem_size;
  int unsigned entry_warps;
  int unsigned cycles;
  int          dump_words;
  int          fd;

  task automatic dcr_write(input logic [11:0] a, input logic [31:0] d);
    @(posedge clk);
    #1;
    dcr_addr  = a;
    dcr_data  = d;
    dcr_valid = 1'b1;
    @(posedge clk);
    #1;
    dcr_valid = 1'b0;
  endtask

  initial begin
    image_file  = "image.hex";
    sparse_file = "";
    dump_file   = "";
    dump_addr   = 64'h0000_0000_0003_0000;
    dump_bytes = 256;
    max_cycles = 2000000;
    grid_x  = 1; grid_y  = 1; grid_z  = 1;
    block_x = 32; block_y = 1; block_z = 1;
    entry_addr = 64'h0000_0000_0001_0000;
    kargs_addr = 64'h0000_0000_0002_0000;
    lmem_size  = 0;

    if ($value$plusargs("IMAGE=%s", image_file)) begin end
    if ($value$plusargs("SPARSE_IMAGE=%s", sparse_file)) begin end
    if ($value$plusargs("MAP_ADDR=%h", map_addr)) begin end
    if ($value$plusargs("MAP_BYTES=%d", map_bytes)) begin end
    if ($value$plusargs("MAPFILE=%s", map_file)) begin end
    if ($value$plusargs("DUMP2_FILE=%s", dump2_file)) begin end
    if ($value$plusargs("DUMP2_ADDR=%h", dump2_addr)) begin end
    if ($value$plusargs("DUMP2_BYTES=%d", dump2_bytes)) begin end
    if ($value$plusargs("DUMP_FILE=%s", dump_file)) begin end
    if ($value$plusargs("DUMP_ADDR=%h", dump_addr)) begin end
    if ($value$plusargs("DUMP_BYTES=%d", dump_bytes)) begin end
    if ($value$plusargs("MAX_CYCLES=%d", max_cycles)) begin end
    if ($value$plusargs("GRID_X=%d", grid_x)) begin end
    if ($value$plusargs("GRID_Y=%d", grid_y)) begin end
    if ($value$plusargs("GRID_Z=%d", grid_z)) begin end
    if ($value$plusargs("BLOCK_X=%d", block_x)) begin end
    if ($value$plusargs("BLOCK_Y=%d", block_y)) begin end
    if ($value$plusargs("BLOCK_Z=%d", block_z)) begin end
    if ($value$plusargs("ENTRY=%h", entry_addr)) begin end
    if ($value$plusargs("KARGS=%h", kargs_addr)) begin end
    if ($value$plusargs("LMEM=%d", lmem_size)) begin end
    if ($value$plusargs("ENTRY_WARPS=%d", entry_warps)) begin end
    if ($test$plusargs("TRACE_MEM")) trace_mem = 1'b1;
    if ($test$plusargs("TRACE_ISSUE")) trace_issue = 1'b1;
    if ($test$plusargs("TRACE_CTRL")) trace_ctrl = 1'b1;
    if ($test$plusargs("TRACE_FU")) trace_fu = 1'b1;
    if ($test$plusargs("TRACE_WB")) trace_wb = 1'b1;
    if ($test$plusargs("TRACE_RF")) trace_rf = 1'b1;
    if ($test$plusargs("TRACE_CSR")) trace_csr = 1'b1;
    if ($test$plusargs("TRACE_CSRPKT")) trace_csrpkt = 1'b1;
    if ($test$plusargs("TRACE_BAR")) trace_bar = 1'b1;
    if ($value$plusargs("WDBG_WARP=%d", wdbg_warp)) begin end
    if ($value$plusargs("WDBG_FROM=%d", wdbg_from)) begin end
    if ($value$plusargs("WDBG_TO=%d", wdbg_to)) begin end
    if ($test$plusargs("TRACE_WARP")) trace_warp = 1'b1;

    for (int i = 0; i < MEM_WORDS; i++) mem[i] = 32'd0;
    $readmemh(image_file, mem);

    // pages of a host-allocated device buffer must exist before the kernel
    // touches them: an access to a page that was never mapped is an error
    if (map_bytes != 0) begin
      for (logic [63:0] pg = map_addr >> SP_PAGE_SHIFT;
           pg <= ((map_addr + 64'(map_bytes) - 64'd1) >> SP_PAGE_SHIFT); pg++)
        void'(sp_touch(pg));
      $display("[tb] mapped %h .. %h (%0d sparse pages in use)",
               map_addr, map_addr + 64'(map_bytes) - 64'd1, sp_pages);
    end
    // a kernel image needs several disjoint pre-mapped regions (stacks, TLS)
    if (map_file != "") begin
      map_fd = $fopen(map_file, "r");
      if (map_fd == 0) begin
        $display("[tb] ERROR: cannot open map file %s", map_file);
        $finish(1);
      end
      map_f_regions = 0;
      while ($fscanf(map_fd, "%h %d", map_f_addr, map_f_bytes) == 2) begin
        for (logic [63:0] pg = map_f_addr >> SP_PAGE_SHIFT;
             pg <= ((map_f_addr + 64'(map_f_bytes) - 64'd1) >> SP_PAGE_SHIFT); pg++)
          void'(sp_touch(pg));
        map_f_regions++;
      end
      $fclose(map_fd);
      $display("[tb] map file %s: %0d regions, %0d sparse pages in use",
               map_file, map_f_regions, sp_pages);
    end
    if (sparse_file != "") begin
      fd = $fopen(sparse_file, "r");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open sparse image %s", sparse_file);
        $finish(1);
      end
      sparse_words = 0;
      while ($fscanf(fd, "%h %h", sparse_a, sparse_d) == 2) begin
        mem_put_word(sparse_a, sparse_d);
        sparse_words++;
      end
      $fclose(fd);
      $display("[tb] sparse image %s: %0d words, %0d pages", sparse_file, sparse_words, sp_pages);
    end
    $display("[tb] image=%s entry=%h kargs=%h grid=%0d,%0d,%0d block=%0d,%0d,%0d",
             image_file, entry_addr, kargs_addr, grid_x, grid_y, grid_z,
             block_x, block_y, block_z);

    // reset
    repeat (4) @(posedge clk);
    #1 rst_n = 1'b1;
    repeat (4) @(posedge clk);

    // program the device control registers
    dcr_write(DCR_STARTUP_ADDR_LO, entry_addr[31:0]);
    dcr_write(DCR_STARTUP_ADDR_HI, entry_addr[63:32]);
    dcr_write(DCR_KERNEL_ENTRY_LO, entry_addr[31:0]);
    dcr_write(DCR_KERNEL_ENTRY_HI, entry_addr[63:32]);
    dcr_write(DCR_STARTUP_ARG_LO,  kargs_addr[31:0]);
    dcr_write(DCR_STARTUP_ARG_HI,  kargs_addr[63:32]);
    dcr_write(DCR_BLOCK_DIM_X,     block_x);
    dcr_write(DCR_BLOCK_DIM_Y,     block_y);
    dcr_write(DCR_BLOCK_DIM_Z,     block_z);
    dcr_write(DCR_GRID_DIM_X,      grid_x);
    dcr_write(DCR_GRID_DIM_Y,      grid_y);
    dcr_write(DCR_GRID_DIM_Z,      grid_z);
    dcr_write(DCR_LMEM_SIZE,       lmem_size);
    dcr_write(DCR_BLOCK_SIZE,      32'd0);
    dcr_write(DCR_ENTRY_WARPS,      entry_warps);

    // launch
    @(posedge clk);
    #1;
    launch_valid = 1'b1;
    @(posedge clk);
    #1;
    launch_valid = 1'b0;

    // wait for completion, an error or the timeout
    cycles = 0;
    while (busy && !halted && (cycles < max_cycles)) begin
      @(posedge clk);
      cycles++;
    end
    repeat (8) @(posedge clk);

    // dump the result window
    if (dump_file != "") begin
      fd = $fopen(dump_file, "w");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open dump file %s", dump_file);
      end else begin
        dump_words = int'(dump_bytes / 4);
        for (int i = 0; i < dump_words; i++)
          $fdisplay(fd, "%08x", mem_get_word(dump_addr + 64'(i * 4)));
        $fclose(fd);
      end
    end

    // second result window (exit-code mailbox)
    if (dump2_file != "") begin
      fd = $fopen(dump2_file, "w");
      if (fd == 0) begin
        $display("[tb] ERROR: cannot open dump file %s", dump2_file);
      end else begin
        dump_words = int'(dump2_bytes / 4);
        for (int i = 0; i < dump_words; i++)
          $fdisplay(fd, "%08x", mem_get_word(dump2_addr + 64'(i * 4)));
        $fclose(fd);
      end
    end

    // performance counters, read one at a time through the indexed port
    for (int i = 0; i < 16; i++) begin
      pmu_sel = 4'(i);
      #1;
      $display("PMU %s=%0d", pmu_name(4'(i)), pmu_data);
    end
    pmu_sel = 4'd0;

    $display("TB_RESULT cycles=%0d busy=%0d halted=%0d err_code=%0d err_pc=%h err_instr=%h cta_done=%0d minstret=%0d mem_errors=%0d sparse_pages=%0d",
             cycles, busy, halted, err_code, err_pc, err_instr, cta_done_count, minstret, mem_errors, sp_pages);
    if (halted) begin
      $display("TB_FAIL halted: err_code=%0d pc=%h instr=%h", err_code, err_pc, err_instr);
      $finish(1);
    end else if (busy) begin
      $display("TB_FAIL timeout after %0d cycles", cycles);
      $finish(1);
    end else if (mem_errors != 0) begin
      $display("TB_FAIL %0d memory accesses outside the image", mem_errors);
      $finish(1);
    end else begin
      $display("TB_PASS");
      $finish(0);
    end
  end

  // -------------------------------------------------------------------------
  // optional instruction trace (hierarchical reference into the core)
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_issue && rst_n && dut.g_core[0].u_core.issue_fire) begin
      $display("[%0t] ISSUE warp=%0d pc=%h instr=%h ctrl=%0d",
               $time, dut.g_core[0].u_core.issue_warp,
               dut.g_core[0].u_core.ibuf_pc[int'(dut.g_core[0].u_core.issue_warp)*XLEN +: XLEN],
               dut.g_core[0].u_core.ibuf_instr[int'(dut.g_core[0].u_core.issue_warp)*32 +: 32],
               dut.g_core[0].u_core.issue_needs_ctrl);
    end
  end

  // -------------------------------------------------------------------------
  // optional control-record trace
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_ctrl && rst_n) begin
      if (dut.g_core[0].u_core.ts_upd_valid)
        $display("[%0t] APPLY  warp=%0d kind=%0d mask=%h pc=%h op=%0d sp=%0d tok=%h err=%b m1=%h res=%h",
                 $time, dut.g_core[0].u_core.cq_out.warp, dut.g_core[0].u_core.cq_out.kind,
                 dut.g_core[0].u_core.cq_out.mask, dut.g_core[0].u_core.cq_out.pc,
                 dut.g_core[0].u_core.ts_upd_op, dut.g_core[0].u_core.ts_upd_sp,
                 dut.g_core[0].u_core.cq_out.val, dut.g_core[0].u_core.ts_upd_error,
                 dut.g_core[0].u_core.ts_mask1, dut.g_core[0].u_core.ts_upd_result);
      $display("[%0t] STATE  active=%b waiting=%b ctrl_pending=%b halted=%0d",
               $time, dut.g_core[0].u_core.ts_active, dut.g_core[0].u_core.ts_waiting,
               dut.g_core[0].u_core.ctrl_pending_q, dut.g_core[0].u_core.halted);
    end
  end

  // -------------------------------------------------------------------------
  // optional barrier trace: what each request asked for and what the slot held
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_bar && rst_n) begin
      if (dut.g_core[0].u_core.bar_req_valid && dut.g_core[0].u_core.bar_req_ready)
        $display("[%0t] BARREQ warp=%0d kind=%0d id=%0d cta=%0d need=%0d slot_valid=%b slot_cta=%0d slot_arr=%b",
                 $time, dut.g_core[0].u_core.ts_upd_warp,
                 dut.g_core[0].u_core.bar_req_kind,
                 dut.g_core[0].u_core.bar_req_id,
                 dut.g_core[0].u_core.bar_req_cta,
                 dut.g_core[0].u_core.bar_req_count,
                 dut.g_core[0].u_core.u_bar.b_valid_q,
                 dut.g_core[0].u_core.u_bar.b_cta_q[dut.g_core[0].u_core.bar_req_id[1:0]],
                 dut.g_core[0].u_core.u_bar.b_arr_q[dut.g_core[0].u_core.bar_req_id[1:0]]);
      if (dut.g_core[0].u_core.bar_rel_valid && dut.g_core[0].u_core.bar_rel_ready)
        $display("[%0t] BARREL warp=%0d mask=%b",
                 $time, dut.g_core[0].u_core.bar_rel_warp,
                 dut.g_core[0].u_core.u_bar.rel_mask_q);
    end
  end

  // -------------------------------------------------------------------------
  // optional single-warp stall probe
  //
  // A warp that stops issuing can be held up in exactly four places: its
  // instruction buffer is empty (fetch), the scoreboard reports a hazard, the
  // shared operand collector is busy, or the warp still owns a control record.
  // The control queue is shared, so a record at its head that cannot be
  // retired blocks every warp; that is why the queue state is printed too.
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_warp && rst_n && (cycles >= wdbg_from) && (cycles <= wdbg_to)) begin
      $display("[%0t] WDBG w=%0d act=%b wait=%b cpend=%b | ibv=%b cnt=%0d pend=%b drop=%b fpc=%h ib0pc=%h ib0=%h fbufv=%b fbufa=%h reqv=%b | candv=%b cand=%0d haz=%b ocr=%b ociss=%b oc=%b%b%b | pndi=%h pndf=%h | cqv=%b cqk=%0d cqw=%0d cqm=%h cqn=%0d cqr=%b stall=%b lsu_idle=%b",
               $time, wdbg_warp,
               dut.g_core[0].u_core.run_active[wdbg_warp],
               dut.g_core[0].u_core.ts_waiting[wdbg_warp],
               dut.g_core[0].u_core.ctrl_pending_q[wdbg_warp],
               dut.g_core[0].u_core.ibuf_valid[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.cnt_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.pend_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.drop_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.fpc_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.ib_pc_q[wdbg_warp][0],
               dut.g_core[0].u_core.u_fetch.ib_instr_q[wdbg_warp][0],
               dut.g_core[0].u_core.u_fetch.fbuf_valid_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.fbuf_addr_q[wdbg_warp],
               dut.g_core[0].u_core.u_fetch.req_valid_q,
               dut.g_core[0].u_core.u_issue.cand_valid,
               dut.g_core[0].u_core.u_issue.cand,
               dut.g_core[0].u_core.u_issue.hazard,
               dut.g_core[0].u_core.u_issue.oc_ready,
               dut.g_core[0].u_core.u_issue.oc_iss_valid,
               dut.g_core[0].u_core.u_issue.u_oc.cur_valid,
               dut.g_core[0].u_core.u_issue.u_oc.a_valid,
               dut.g_core[0].u_core.u_issue.u_oc.b_valid,
               dut.g_core[0].u_core.u_issue.u_sb.pend_int_q[wdbg_warp],
               dut.g_core[0].u_core.u_issue.u_sb.pend_fp_q[wdbg_warp],
               dut.g_core[0].u_core.cq_out_valid,
               dut.g_core[0].u_core.cq_out.kind,
               dut.g_core[0].u_core.cq_out.warp,
               dut.g_core[0].u_core.cq_out.mask,
               dut.g_core[0].u_core.u_cq.count,
               dut.g_core[0].u_core.cq_in_ready,
               dut.g_core[0].u_core.cq_retire_stall,
               dut.g_core[0].u_core.lsu_idle);
    end
  end

  // -------------------------------------------------------------------------
  // optional functional-unit packet trace
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_fu && rst_n) begin
      for (int i = 0; i < 8; i++) begin
        pkt_t p;
        p = dut.g_core[0].u_core.fu_pkt[i];
        if (dut.g_core[0].u_core.pkt_valid[i] && dut.g_core[0].u_core.pkt_ready[i]) begin
          $display("[%0t] FUPKT fu=%0d warp=%0d slice=%0d lmask=%b op=%0d op32=%0d rd=%0d tag=%0d first=%0d last=%0d s1=%h|%h|%h|%h s2=%h|%h|%h|%h",
                   $time, i, p.warp, p.slice, p.lmask, p.op, p.op32, p.rd, p.tag,
                   p.first, p.last,
                   p.src1[0*XLEN +: XLEN], p.src1[1*XLEN +: XLEN],
                   p.src1[2*XLEN +: XLEN], p.src1[3*XLEN +: XLEN],
                   p.src2[0*XLEN +: XLEN], p.src2[1*XLEN +: XLEN],
                   p.src2[2*XLEN +: XLEN], p.src2[3*XLEN +: XLEN]);
        end
      end
    end
  end

  // -------------------------------------------------------------------------
  // optional register-file writeback trace
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_wb && rst_n && dut.g_core[0].u_core.rf_wen) begin
      $display("[%0t] RFWB warp=%0d slice=%0d reg=%0d lmask=%b data=%h|%h|%h|%h",
               $time, dut.g_core[0].u_core.rf_wwarp, dut.g_core[0].u_core.rf_wslice, dut.g_core[0].u_core.rf_wreg,
               dut.g_core[0].u_core.rf_wlmask,
               dut.g_core[0].u_core.rf_wdata[0*XLEN +: XLEN], dut.g_core[0].u_core.rf_wdata[1*XLEN +: XLEN],
               dut.g_core[0].u_core.rf_wdata[2*XLEN +: XLEN], dut.g_core[0].u_core.rf_wdata[3*XLEN +: XLEN]);
    end
  end

  // -------------------------------------------------------------------------
  // optional CSR packet trace: what the CSR unit was asked to read or write
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_csrpkt && rst_n) begin
      if (dut.g_core[0].u_core.u_csr.in_valid && dut.g_core[0].u_core.u_csr.in_ready)
        $display("[%0t] CSRPkt warp=%0d slice=%0d last=%0d op=%0d addr=%h lmask=%h wval=%h wdo=%b s1=%h %h %h %h",
                 $time, dut.g_core[0].u_core.u_csr.in_pkt.warp, dut.g_core[0].u_core.u_csr.in_pkt.slice,
                 dut.g_core[0].u_core.u_csr.in_pkt.last, dut.g_core[0].u_core.u_csr.in_pkt.op,
                 dut.g_core[0].u_core.u_csr.addr, dut.g_core[0].u_core.u_csr.in_pkt.lmask,
                 dut.g_core[0].u_core.u_csr.wval, dut.g_core[0].u_core.u_csr.wdo,
                 dut.g_core[0].u_core.u_csr.in_pkt.src1[0 +: XLEN],
                 dut.g_core[0].u_core.u_csr.in_pkt.src1[XLEN +: XLEN],
                 dut.g_core[0].u_core.u_csr.in_pkt.src1[2*XLEN +: XLEN],
                 dut.g_core[0].u_core.u_csr.in_pkt.src1[3*XLEN +: XLEN]);
    end
  end

  // -------------------------------------------------------------------------
  // optional per-warp CSR state trace
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_csr && rst_n) begin
      if (dut.g_core[0].u_core.u_csr.init_valid)
        $display("[%0t] CSRINIT warp=%0d from_warp=%0d src=%0d kargs=%h",
                 $time, dut.g_core[0].u_core.u_csr.init_warp, dut.g_core[0].u_core.u_csr.init_from_warp,
                 dut.g_core[0].u_core.u_csr.init_src_warp, dut.g_core[0].u_core.u_csr.init_mscratch);
      $display("[%0t] MSCRATCH w0=%h w1=%h w2=%h w3=%h",
               $time,
               dut.g_core[0].u_core.u_csr.mscratch_q[0], dut.g_core[0].u_core.u_csr.mscratch_q[1],
               dut.g_core[0].u_core.u_csr.mscratch_q[2], dut.g_core[0].u_core.u_csr.mscratch_q[3]);
    end
  end

  // -------------------------------------------------------------------------
  // optional collector pipeline / register-file read trace
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (trace_rf && rst_n && (dut.g_core[0].u_core.u_issue.u_oc.cur_valid ||
                              dut.g_core[0].u_core.u_issue.u_oc.a_valid  ||
                              dut.g_core[0].u_core.u_issue.u_oc.b_valid)) begin
      $display("[%0t] OC cur_v=%b cur_sl=%0d inow=%b ren=%b rd_sl=%0d reg0=%0d reg1=%0d rdata=%h|%h|%h|%h a_v=%b a_sl=%0d a_rdy=%b b_v=%b",
               $time,
               dut.g_core[0].u_core.u_issue.u_oc.cur_valid,
               dut.g_core[0].u_core.u_issue.u_oc.cur_slice,
               dut.g_core[0].u_core.u_issue.u_oc.issue_now,
               dut.g_core[0].u_core.rf_ren,
               dut.g_core[0].u_core.rf_slice[2:0],
               dut.g_core[0].u_core.rf_reg[4:0],
               dut.g_core[0].u_core.rf_reg[9:5],
               dut.g_core[0].u_core.rf_rdata[0*XLEN +: XLEN],
               dut.g_core[0].u_core.rf_rdata[1*XLEN +: XLEN],
               dut.g_core[0].u_core.rf_rdata[2*XLEN +: XLEN],
               dut.g_core[0].u_core.rf_rdata[3*XLEN +: XLEN],
               dut.g_core[0].u_core.u_issue.u_oc.a_valid,
               dut.g_core[0].u_core.u_issue.u_oc.a_slice,
               dut.g_core[0].u_core.u_issue.u_oc.a_ready,
               dut.g_core[0].u_core.u_issue.u_oc.b_valid);
    end
  end

  // -------------------------------------------------------------------------
  // watchdog on the error outputs
  // -------------------------------------------------------------------------
  always @(posedge clk) begin
    if (rst_n && halted) begin
      $display("[%0t] CORE HALTED err_code=%0d err_pc=%h err_instr=%h",
               $time, err_code, err_pc, err_instr);
    end
  end

endmodule
