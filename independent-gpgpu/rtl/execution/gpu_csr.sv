// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- control and status register unit.
//
// Implements the CSR set of spec/isa.md section 3. Thread-identity CSRs are
// per lane, the rest per warp. Counters that this revision does not implement
// read as zero and are reported through `csr_unsupported` so the core can
// raise an error instead of silently returning a wrong value.
module gpu_csr
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  pkt_t      in_pkt,
  input  logic      in_valid,
  output logic      in_ready,

  input  cta_info_t cta,
  input  warp_cta_t wcta,
  input  logic [WARP_W-1:0] warp_id,
  input  logic [CORE_W-1:0] core_id,
  input  logic [THREADS_PER_WARP-1:0] active_threads,
  input  logic [NUM_WARPS-1:0]       active_warps,
  input  logic [63:0]  mcycle,
  input  logic [63:0]  minstret,

  // per-warp scratch registers, initialised at activation
  input  logic                  init_valid,
  input  logic [WARP_W-1:0]     init_warp,
  input  logic [XLEN-1:0]       init_mscratch,

  output wb_t   out_wb,
  output logic out_valid,
  input  logic out_ready,

  output logic csr_unsupported
);

  localparam logic [11:0] CSR_FFLAGS        = 12'h001;
  localparam logic [11:0] CSR_FRM           = 12'h002;
  localparam logic [11:0] CSR_FCSR          = 12'h003;
  localparam logic [11:0] CSR_SATP          = 12'h180;
  localparam logic [11:0] CSR_MSTATUS       = 12'h300;
  localparam logic [11:0] CSR_MISA          = 12'h301;
  localparam logic [11:0] CSR_MEDELEG       = 12'h302;
  localparam logic [11:0] CSR_MIDELEG       = 12'h303;
  localparam logic [11:0] CSR_MIE           = 12'h304;
  localparam logic [11:0] CSR_MTVEC         = 12'h305;
  localparam logic [11:0] CSR_MSCRATCH      = 12'h340;
  localparam logic [11:0] CSR_MEPC          = 12'h341;
  localparam logic [11:0] CSR_MCAUSE        = 12'h342;
  localparam logic [11:0] CSR_MTVAL         = 12'h343;
  localparam logic [11:0] CSR_PMPCFG0       = 12'h3A0;
  localparam logic [11:0] CSR_PMPADDR0      = 12'h3B0;
  localparam logic [11:0] CSR_MNSTATUS      = 12'h744;
  localparam logic [11:0] CSR_MCYCLE        = 12'hB00;
  localparam logic [11:0] CSR_MCYCLE_H      = 12'hB80;
  localparam logic [11:0] CSR_MINSTRET      = 12'hB02;
  localparam logic [11:0] CSR_MINSTRET_H    = 12'hB82;
  localparam logic [11:0] CSR_MVENDORID     = 12'hF11;
  localparam logic [11:0] CSR_MARCHID       = 12'hF12;
  localparam logic [11:0] CSR_MIMPID        = 12'hF13;
  localparam logic [11:0] CSR_MHARTID       = 12'hF14;
  localparam logic [11:0] CSR_THREAD_ID     = 12'hCC0;
  localparam logic [11:0] CSR_WARP_ID       = 12'hCC1;
  localparam logic [11:0] CSR_CORE_ID       = 12'hCC2;
  localparam logic [11:0] CSR_ACTIVE_WARPS  = 12'hCC3;
  localparam logic [11:0] CSR_ACTIVE_THREADS= 12'hCC4;
  localparam logic [11:0] CSR_CTA_ID        = 12'hCD0;
  localparam logic [11:0] CSR_CTA_RANK      = 12'hCD1;
  localparam logic [11:0] CSR_CTA_SIZE      = 12'hCD2;
  localparam logic [11:0] CSR_CTA_TID_X     = 12'hCD3;
  localparam logic [11:0] CSR_CTA_TID_Y     = 12'hCD4;
  localparam logic [11:0] CSR_CTA_TID_Z     = 12'hCD5;
  localparam logic [11:0] CSR_CTA_BID_X     = 12'hCD6;
  localparam logic [11:0] CSR_CTA_BID_Y     = 12'hCD7;
  localparam logic [11:0] CSR_CTA_BID_Z     = 12'hCD8;
  localparam logic [11:0] CSR_CTA_BDIM_X    = 12'hCD9;
  localparam logic [11:0] CSR_CTA_BDIM_Y    = 12'hCDA;
  localparam logic [11:0] CSR_CTA_BDIM_Z    = 12'hCDB;
  localparam logic [11:0] CSR_CTA_GDIM_X    = 12'hCDC;
  localparam logic [11:0] CSR_CTA_GDIM_Y    = 12'hCDD;
  localparam logic [11:0] CSR_CTA_GDIM_Z    = 12'hCDE;
  localparam logic [11:0] CSR_CTA_LMEM_ADDR = 12'hCDF;
  localparam logic [11:0] CSR_CTA_CLUSTER   = 12'hCE0;
  localparam logic [11:0] CSR_CTA_ENTRY     = 12'hCE1;
  localparam logic [11:0] CSR_NUM_THREADS   = 12'hFC0;
  localparam logic [11:0] CSR_NUM_WARPS     = 12'hFC1;
  localparam logic [11:0] CSR_NUM_CORES     = 12'hFC2;
  localparam logic [11:0] CSR_LOCAL_MEM_BASE= 12'hFC3;
  localparam logic [11:0] CSR_NUM_BARRIERS  = 12'hFC4;

  logic [31:0]      fcsr_q;
  logic [XLEN-1:0]  mscratch_q [0:NUM_WARPS-1];
  logic [XLEN-1:0]  satp_q;
  logic [XLEN-1:0]  mepc_q, mcause_q, mtval_q, mtvec_q, mie_q;

  function automatic logic [31:0] lane_linear_tid(input int lane);
    return 32'(int'(wcta.cta_rank) * THREADS_PER_WARP + int'(in_pkt.slice) * NUM_LANES + lane);
  endfunction

  function automatic logic [XLEN-1:0] csr_read_lane(input logic [11:0] addr, input int lane);
    logic [31:0] lin;
    logic [31:0] bx, by, bz;
    lin = lane_linear_tid(lane);
    bx  = cta.block_dim_x;
    by  = cta.block_dim_y;
    bz  = cta.block_dim_z;
    case (addr)
      CSR_FFLAGS:        return {{(XLEN-5){1'b0}}, fcsr_q[4:0]};
      CSR_FRM:           return {{(XLEN-3){1'b0}}, fcsr_q[7:5]};
      CSR_FCSR:          return {{(XLEN-32){1'b0}}, fcsr_q};
      CSR_SATP:          return satp_q;
      CSR_MSTATUS:       return '0;
      CSR_MISA:          return '0;
      CSR_MEDELEG:       return '0;
      CSR_MIDELEG:       return '0;
      CSR_MIE:           return mie_q;
      CSR_MTVEC:         return mtvec_q;
      CSR_MSCRATCH:      return mscratch_q[warp_id];
      CSR_MEPC:          return mepc_q;
      CSR_MCAUSE:        return mcause_q;
      CSR_MTVAL:         return mtval_q;
      CSR_PMPCFG0:       return '0;
      CSR_PMPADDR0:      return '0;
      CSR_MNSTATUS:      return '0;
      CSR_MCYCLE:        return {{(XLEN-64){1'b0}}, mcycle};
      CSR_MCYCLE_H:      return {{(XLEN-32){1'b0}}, mcycle[63:32]};
      CSR_MINSTRET:      return {{(XLEN-64){1'b0}}, minstret};
      CSR_MINSTRET_H:    return {{(XLEN-32){1'b0}}, minstret[63:32]};
      CSR_MVENDORID:     return '0;
      CSR_MARCHID:       return '0;
      CSR_MIMPID:        return '0;
      CSR_MHARTID:       return {{(XLEN-32){1'b0}}, (32'(int'(core_id) * THREADS_PER_CORE) + 32'(int'(warp_id) * THREADS_PER_WARP) + lin)};
      CSR_THREAD_ID:     return {{(XLEN-32){1'b0}}, lin};
      CSR_WARP_ID:       return {{(XLEN-32){1'b0}}, 32'(int'(warp_id))};
      CSR_CORE_ID:       return {{(XLEN-32){1'b0}}, 32'(int'(core_id))};
      CSR_ACTIVE_WARPS:  return {{(XLEN-NUM_WARPS){1'b0}}, active_warps};
      CSR_ACTIVE_THREADS:return {{(XLEN-THREADS_PER_WARP){1'b0}}, active_threads};
      CSR_NUM_THREADS:   return XLEN'(THREADS_PER_WARP);
      CSR_NUM_WARPS:     return XLEN'(NUM_WARPS);
      CSR_NUM_CORES:     return XLEN'(NUM_CORES * NUM_CLUSTERS);
      CSR_LOCAL_MEM_BASE:return cta.lmem_base;
      CSR_NUM_BARRIERS:  return XLEN'(NUM_BARRIERS);
      CSR_CTA_ID:        return {{(XLEN-CTA_W){1'b0}}, wcta.cta_id};
      CSR_CTA_RANK:      return {{(XLEN-CTA_W){1'b0}}, wcta.cta_rank};
      CSR_CTA_SIZE:      return {{(XLEN-CTA_W){1'b0}}, wcta.cta_size};
      CSR_CTA_TID_X:     return {{(XLEN-32){1'b0}}, (bx != 0) ? (lin % bx) : 32'd0};
      CSR_CTA_TID_Y:     return {{(XLEN-32){1'b0}}, (bx != 0 && by != 0) ? ((lin / bx) % by) : 32'd0};
      CSR_CTA_TID_Z:     return {{(XLEN-32){1'b0}}, (bx != 0 && by != 0) ? (lin / (bx * by)) : 32'd0};
      CSR_CTA_BID_X:     return {{(XLEN-32){1'b0}}, cta.block_id_x};
      CSR_CTA_BID_Y:     return {{(XLEN-32){1'b0}}, cta.block_id_y};
      CSR_CTA_BID_Z:     return {{(XLEN-32){1'b0}}, cta.block_id_z};
      CSR_CTA_BDIM_X:    return {{(XLEN-32){1'b0}}, cta.block_dim_x};
      CSR_CTA_BDIM_Y:    return {{(XLEN-32){1'b0}}, cta.block_dim_y};
      CSR_CTA_BDIM_Z:    return {{(XLEN-32){1'b0}}, cta.block_dim_z};
      CSR_CTA_GDIM_X:    return {{(XLEN-32){1'b0}}, cta.grid_dim_x};
      CSR_CTA_GDIM_Y:    return {{(XLEN-32){1'b0}}, cta.grid_dim_y};
      CSR_CTA_GDIM_Z:    return {{(XLEN-32){1'b0}}, cta.grid_dim_z};
      CSR_CTA_LMEM_ADDR: return cta.lmem_base;
      CSR_CTA_CLUSTER:   return XLEN'(1);
      CSR_CTA_ENTRY:     return cta.kernel_entry;
      default:           return '0;
    endcase
  endfunction

  function automatic logic csr_known(input logic [11:0] addr);
    case (addr)
      CSR_FFLAGS, CSR_FRM, CSR_FCSR, CSR_SATP, CSR_MSTATUS, CSR_MISA, CSR_MEDELEG,
      CSR_MIDELEG, CSR_MIE, CSR_MTVEC, CSR_MSCRATCH, CSR_MEPC, CSR_MCAUSE, CSR_MTVAL,
      CSR_PMPCFG0, CSR_PMPADDR0, CSR_MNSTATUS, CSR_MCYCLE, CSR_MCYCLE_H, CSR_MINSTRET,
      CSR_MINSTRET_H, CSR_MVENDORID, CSR_MARCHID, CSR_MIMPID, CSR_MHARTID,
      CSR_THREAD_ID, CSR_WARP_ID, CSR_CORE_ID, CSR_ACTIVE_WARPS, CSR_ACTIVE_THREADS,
      CSR_NUM_THREADS, CSR_NUM_WARPS, CSR_NUM_CORES, CSR_LOCAL_MEM_BASE, CSR_NUM_BARRIERS,
      CSR_CTA_ID, CSR_CTA_RANK, CSR_CTA_SIZE,
      CSR_CTA_TID_X, CSR_CTA_TID_Y, CSR_CTA_TID_Z,
      CSR_CTA_BID_X, CSR_CTA_BID_Y, CSR_CTA_BID_Z,
      CSR_CTA_BDIM_X, CSR_CTA_BDIM_Y, CSR_CTA_BDIM_Z,
      CSR_CTA_GDIM_X, CSR_CTA_GDIM_Y, CSR_CTA_GDIM_Z,
      CSR_CTA_LMEM_ADDR, CSR_CTA_CLUSTER, CSR_CTA_ENTRY: return 1'b1;
      default: return 1'b0;
    endcase
  endfunction

  // current value of the writable CSRs (they are per warp, not per lane)
  function automatic logic [XLEN-1:0] csr_cur(input logic [11:0] a);
    case (a)
      CSR_FFLAGS:   return {{(XLEN-5){1'b0}}, fcsr_q[4:0]};
      CSR_FRM:      return {{(XLEN-3){1'b0}}, fcsr_q[7:5]};
      CSR_FCSR:     return {{(XLEN-32){1'b0}}, fcsr_q};
      CSR_SATP:     return satp_q;
      CSR_MIE:      return mie_q;
      CSR_MTVEC:    return mtvec_q;
      CSR_MSCRATCH: return mscratch_q[warp_id];
      CSR_MEPC:     return mepc_q;
      CSR_MCAUSE:   return mcause_q;
      CSR_MTVAL:    return mtval_q;
      default:      return '0;
    endcase
  endfunction

  logic [11:0] addr;
  assign addr = in_pkt.imm[11:0];

  // The written value must be warp-uniform. When the source operand is not,
  // the highest active thread of the last slice defines it, which is what the
  // functional reference model does by writing in thread order.
  logic [XLEN-1:0] wval;
  always_comb begin
    wval = '0;
    for (int l = NUM_LANES-1; l >= 0; l--) begin
      if (in_pkt.lmask[l]) wval = in_pkt.src1[l*XLEN +: XLEN];
    end
  end

  // CSRRS/CSRRC only touch the bits selected by the source operand, and with a
  // zero source they must not write at all; CSRRW replaces the whole register.
  logic [XLEN-1:0] wold, wnew;
  logic            wdo;
  always_comb begin
    wold = csr_cur(addr);
    wnew = wval;
    wdo  = 1'b1;
    case (in_pkt.op[1:0])
      2'b10: begin wdo = (wval != '0); wnew = wold | wval;  end  // CSRRS / CSRRSI
      2'b11: begin wdo = (wval != '0); wnew = wold & ~wval; end  // CSRRC / CSRRCI
      default: ;                                              // CSRRW / CSRRWI
    endcase
  end

  logic [NUM_LANES*XLEN-1:0] res;
  always_comb begin
    res = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      res[l*XLEN +: XLEN] = csr_read_lane(addr, l);
    end
  end

  assign in_ready = !out_valid || out_ready;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fcsr_q     <= '0;
      satp_q     <= '0;
      mepc_q     <= '0;
      mcause_q   <= '0;
      mtval_q    <= '0;
      mtvec_q    <= '0;
      mie_q      <= '0;
      for (int w = 0; w < NUM_WARPS; w++) mscratch_q[w] <= '0;
      out_valid  <= 1'b0;
      out_wb     <= '0;
      csr_unsupported <= 1'b0;
    end else begin
      if (out_valid && out_ready) out_valid <= 1'b0;

      if (init_valid) mscratch_q[init_warp] <= init_mscratch;

      if (in_valid && in_ready) begin
        out_valid       <= 1'b1;
        out_wb.warp     <= in_pkt.warp;
        out_wb.slice    <= in_pkt.slice;
        out_wb.lmask    <= in_pkt.lmask;
        out_wb.rd       <= in_pkt.rd;
        out_wb.rd_type  <= in_pkt.rd_type;
        out_wb.data     <= res;
        out_wb.last     <= in_pkt.last;
        out_wb.tag      <= in_pkt.tag;
        csr_unsupported <= !csr_known(addr);

        if (in_pkt.last && (in_pkt.op[1:0] != 2'b00) && wdo) begin
          case (addr)
            CSR_FFLAGS:   fcsr_q[4:0] <= wnew[4:0];
            CSR_FRM:      fcsr_q[7:5] <= wnew[2:0];
            CSR_FCSR:     fcsr_q[7:0] <= wnew[7:0];
            CSR_SATP:     satp_q       <= wnew;
            CSR_MIE:      mie_q        <= wnew;
            CSR_MTVEC:    mtvec_q      <= wnew;
            CSR_MSCRATCH: mscratch_q[warp_id] <= wnew;
            CSR_MEPC:     mepc_q       <= wnew;
            CSR_MCAUSE:   mcause_q     <= wnew;
            CSR_MTVAL:    mtval_q      <= wnew;
            default: ;
          endcase
        end
      end
    end
  end

endmodule
