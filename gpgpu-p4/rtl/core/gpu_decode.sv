// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- instruction decoder.
//
// Purely combinational. Covers RV64I/M/A/F/D, Zicond, Zacas and the custom
// warp-control / vote / shuffle encodings of the GPU ISA extension. Anything
// not listed here is marked illegal, and the core reports it as an unsupported
// instruction rather than silently doing something else.
module gpu_decode
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic [31:0] instr,
  output dec_t        dec
);

  // opcode groups
  localparam logic [6:0] OP_LOAD    = 7'b0000011;
  localparam logic [6:0] OP_STORE   = 7'b0100011;
  localparam logic [6:0] OP_MADD    = 7'b0110011;  // M extension
  localparam logic [6:0] OP_IMM     = 7'b0010011;
  localparam logic [6:0] OP_IMM32   = 7'b0011011;
  localparam logic [6:0] OP_32      = 7'b0111011;
  localparam logic [6:0] OP_FP      = 7'b1010011;
  localparam logic [6:0] OP_BRANCH  = 7'b1100011;
  localparam logic [6:0] OP_JALR    = 7'b1100111;
  localparam logic [6:0] OP_JAL     = 7'b1101111;
  localparam logic [6:0] OP_LUI     = 7'b0110111;
  localparam logic [6:0] OP_AUIPC   = 7'b0010111;
  localparam logic [6:0] OP_FLOAD   = 7'b0000111;
  localparam logic [6:0] OP_FSTORE  = 7'b0100111;
  localparam logic [6:0] OP_FMADD   = 7'b1000011;
  localparam logic [6:0] OP_FMSUB   = 7'b1000111;
  localparam logic [6:0] OP_FNMSUB  = 7'b1001011;
  localparam logic [6:0] OP_FNMADD  = 7'b1001111;
  localparam logic [6:0] OP_AMO     = 7'b0101111;
  localparam logic [6:0] OP_MISC    = 7'b0001111;  // fence
  localparam logic [6:0] OP_SYSTEM  = 7'b1110011;  // csr
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;  // warp control / vote / shuffle
  localparam logic [6:0] OP_CUSTOM1 = 7'b0101011;  // wgather

  logic [6:0]  opcode;
  logic [4:0]  rd, rs1, rs2, rs3;
  logic [2:0]  funct3;
  logic [6:0]  funct7;
  logic [4:0]  funct5;
  logic [1:0]  fmt;

  assign opcode = instr[6:0];
  assign rd     = instr[11:7];
  assign rs1    = instr[19:15];
  assign rs2    = instr[24:20];
  assign rs3    = instr[31:27];
  assign funct3 = instr[14:12];
  assign funct7 = instr[31:25];
  assign funct5 = instr[31:27];
  assign fmt    = instr[26:25];

  // Floating-point field validation. The format field has exactly two defined
  // values (00 = single, 01 = double); 10 and 11 are reserved. An operation
  // that carries a rounding-mode field must not use the two reserved modes
  // 101 and 110. Either violation is an illegal instruction: the alternative
  // would be to reinterpret the encoding silently.
  logic fmt_ok, rm_ok;
  assign fmt_ok = (fmt == 2'b00) || (fmt == 2'b01);
  assign rm_ok  = (funct3 != 3'b101) && (funct3 != 3'b110);

  // set by the decode of an operation whose funct3 field is a rounding mode
  logic rm_used;

  // immediates
  logic [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j;

  always_comb begin
    imm_i = {{(XLEN-12){instr[31]}}, instr[31:20]};
    imm_s = {{(XLEN-12){instr[31]}}, instr[31:25], instr[11:7]};
    imm_b = {{(XLEN-13){instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    imm_u = {{(XLEN-32){instr[31]}}, instr[31:12], 12'b0};
    imm_j = {{(XLEN-21){instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};
  end

  always_comb begin
    dec            = '0;
    dec.instr      = instr;
    dec.opcode     = opcode;
    dec.rd         = rd;
    dec.rs1        = rs1;
    dec.rs2        = rs2;
    dec.rs3        = rs3;
    dec.funct3     = funct3;
    dec.funct7     = funct7;
    dec.fu         = FU_NONE;
    dec.op         = '0;
    dec.rd_type    = RT_NONE;
    dec.rs1_type   = RT_NONE;
    dec.rs2_type   = RT_NONE;
    dec.rs3_type   = RT_NONE;
    dec.rs1_used   = 1'b0;
    dec.rs2_used   = 1'b0;
    dec.rs3_used   = 1'b0;
    dec.rd_used    = 1'b0;
    dec.imm        = '0;
    dec.is_branch  = 1'b0;
    dec.is_jump    = 1'b0;
    dec.is_warp    = 1'b0;
    dec.is_csr     = 1'b0;
    dec.is_fp_fmt_d = 1'b0;
    dec.illegal    = 1'b1;
    dec.unsupported = 1'b0;
    rm_used        = 1'b0;

    case (opcode)
      // -------------------------------------------------------------------
      OP_LUI: begin
        dec.fu      = FU_ALU;
        dec.op      = ALU_LUI;
        dec.rd_type = RT_INT;
        dec.rd_used = 1'b1;
        dec.imm     = imm_u;
        dec.illegal = 1'b0;
      end
      OP_AUIPC: begin
        dec.fu      = FU_ALU;
        dec.op      = ALU_AUIPC;
        dec.rd_type = RT_INT;
        dec.rd_used = 1'b1;
        dec.imm     = imm_u;
        dec.illegal = 1'b0;
      end
      OP_JAL: begin
        dec.fu      = FU_ALU;
        dec.op      = ALU_JAL;
        dec.rd_type = RT_INT;
        dec.rd_used = 1'b1;
        dec.imm     = imm_j;
        dec.is_jump = 1'b1;
        dec.illegal = 1'b0;
      end
      OP_JALR: begin
        dec.fu       = FU_ALU;
        dec.op       = ALU_JALR;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.imm      = imm_i;
        dec.is_jump  = 1'b1;
        dec.illegal  = 1'b0;
      end
      OP_BRANCH: begin
        dec.fu       = FU_ALU;
        dec.rs1_type = RT_INT;
        dec.rs2_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rs2_used = 1'b1;
        dec.imm      = imm_b;
        dec.is_branch = 1'b1;
        case (funct3)
          3'b000: begin dec.op = ALU_BEQ;  dec.illegal = 1'b0; end
          3'b001: begin dec.op = ALU_BNE;  dec.illegal = 1'b0; end
          3'b100: begin dec.op = ALU_BLT;  dec.illegal = 1'b0; end
          3'b101: begin dec.op = ALU_BGE;  dec.illegal = 1'b0; end
          3'b110: begin dec.op = ALU_BLTU; dec.illegal = 1'b0; end
          3'b111: begin dec.op = ALU_BGEU; dec.illegal = 1'b0; end
          default: ;
        endcase
      end
      // -------------------------------------------------------------------
      OP_LOAD: begin
        dec.fu       = FU_LSU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.imm      = imm_i;
        case (funct3)
          3'b000: begin dec.op = LSU_LB;  dec.illegal = 1'b0; end
          3'b001: begin dec.op = LSU_LH;  dec.illegal = 1'b0; end
          3'b010: begin dec.op = LSU_LW;  dec.illegal = 1'b0; end
          3'b011: begin dec.op = LSU_LD;  dec.illegal = 1'b0; end
          3'b100: begin dec.op = LSU_LBU; dec.illegal = 1'b0; end
          3'b101: begin dec.op = LSU_LHU; dec.illegal = 1'b0; end
          3'b110: begin dec.op = LSU_LWU; dec.illegal = 1'b0; end
          default: ;
        endcase
      end
      OP_STORE: begin
        dec.fu       = FU_LSU;
        dec.rs1_type = RT_INT;
        dec.rs2_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rs2_used = 1'b1;
        dec.imm      = imm_s;
        case (funct3)
          3'b000: begin dec.op = LSU_SB; dec.illegal = 1'b0; end
          3'b001: begin dec.op = LSU_SH; dec.illegal = 1'b0; end
          3'b010: begin dec.op = LSU_SW; dec.illegal = 1'b0; end
          3'b011: begin dec.op = LSU_SD; dec.illegal = 1'b0; end
          default: ;
        endcase
      end
      // -------------------------------------------------------------------
      OP_IMM: begin
        dec.fu       = FU_ALU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.imm      = imm_i;
        case (funct3)
          3'b000: begin dec.op = ALU_ADD;  dec.illegal = 1'b0; end
          3'b010: begin dec.op = ALU_SLT;  dec.illegal = 1'b0; end
          3'b011: begin dec.op = ALU_SLTU; dec.illegal = 1'b0; end
          3'b100: begin dec.op = ALU_XOR;  dec.illegal = 1'b0; end
          3'b110: begin dec.op = ALU_OR;   dec.illegal = 1'b0; end
          3'b111: begin dec.op = ALU_AND;  dec.illegal = 1'b0; end
          3'b001: begin
            // RV64 shift-immediate: funct7[0] carries shamt[5], so the legal
            // encodings are funct7[6:1] == 000000 with shamt 0..63
            if (funct7[6:1] == 6'b000000) begin dec.op = ALU_SLL; dec.illegal = 1'b0; end
          end
          3'b101: begin
            if (funct7[6:1] == 6'b000000)      begin dec.op = ALU_SRL; dec.illegal = 1'b0; end
            else if (funct7[6:1] == 6'b010000) begin dec.op = ALU_SRA; dec.illegal = 1'b0; end
          end
          default: ;
        endcase
      end
      OP_IMM32: begin
        dec.fu       = FU_ALU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.imm      = imm_i;
        dec.is_op32  = 1'b1;
        case (funct3)
          3'b000: begin dec.op = ALU_ADD;  dec.illegal = 1'b0; end  // addiw
          3'b001: begin
            if (funct7 == 7'b0000000) begin dec.op = ALU_SLL; dec.illegal = 1'b0; end
          end
          3'b101: begin
            if (funct7 == 7'b0000000)      begin dec.op = ALU_SRL; dec.illegal = 1'b0; end
            else if (funct7 == 7'b0100000) begin dec.op = ALU_SRA; dec.illegal = 1'b0; end
          end
          default: ;
        endcase
      end
      // -------------------------------------------------------------------
      OP_MADD: begin
        dec.rs1_type = RT_INT;
        dec.rs2_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rs2_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        if (funct7 == 7'b0000001) begin
          // M extension
          case (funct3)
            3'b000: begin dec.fu = FU_MUL; dec.op = ALU_MUL;    dec.illegal = 1'b0; end
            3'b001: begin dec.fu = FU_MUL; dec.op = ALU_MULH;   dec.illegal = 1'b0; end
            3'b010: begin dec.fu = FU_MUL; dec.op = ALU_MULHSU; dec.illegal = 1'b0; end
            3'b011: begin dec.fu = FU_MUL; dec.op = ALU_MULHU;  dec.illegal = 1'b0; end
            3'b100: begin dec.fu = FU_DIV; dec.op = ALU_DIV;    dec.illegal = 1'b0; end
            3'b101: begin dec.fu = FU_DIV; dec.op = ALU_DIVU;   dec.illegal = 1'b0; end
            3'b110: begin dec.fu = FU_DIV; dec.op = ALU_REM;    dec.illegal = 1'b0; end
            3'b111: begin dec.fu = FU_DIV; dec.op = ALU_REMU;   dec.illegal = 1'b0; end
            default: ;
          endcase
        end else if (funct7 == 7'b0000111) begin
          // Zicond
          dec.fu = FU_ALU;
          case (funct3)
            3'b101: begin dec.op = ALU_CZERO_EQZ; dec.illegal = 1'b0; end
            3'b111: begin dec.op = ALU_CZERO_NEZ; dec.illegal = 1'b0; end
            default: ;
          endcase
        end else begin
          dec.fu = FU_ALU;
          case (funct3)
            3'b000: begin
              if (funct7 == 7'b0000000)      begin dec.op = ALU_ADD; dec.illegal = 1'b0; end
              else if (funct7 == 7'b0100000) begin dec.op = ALU_SUB; dec.illegal = 1'b0; end
            end
            3'b001: begin if (funct7 == 7'b0000000) begin dec.op = ALU_SLL;  dec.illegal = 1'b0; end end
            3'b010: begin if (funct7 == 7'b0000000) begin dec.op = ALU_SLT;  dec.illegal = 1'b0; end end
            3'b011: begin if (funct7 == 7'b0000000) begin dec.op = ALU_SLTU; dec.illegal = 1'b0; end end
            3'b100: begin if (funct7 == 7'b0000000) begin dec.op = ALU_XOR;  dec.illegal = 1'b0; end end
            3'b101: begin
              if (funct7 == 7'b0000000)      begin dec.op = ALU_SRL; dec.illegal = 1'b0; end
              else if (funct7 == 7'b0100000) begin dec.op = ALU_SRA; dec.illegal = 1'b0; end
            end
            3'b110: begin if (funct7 == 7'b0000000) begin dec.op = ALU_OR;   dec.illegal = 1'b0; end end
            3'b111: begin if (funct7 == 7'b0000000) begin dec.op = ALU_AND;  dec.illegal = 1'b0; end end
            default: ;
          endcase
        end
      end
      OP_32: begin
        dec.rs1_type = RT_INT;
        dec.rs2_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rs2_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.is_op32  = 1'b1;
        if (funct7 == 7'b0000001) begin
          case (funct3)
            3'b000: begin dec.fu = FU_MUL; dec.op = ALU_MULW;  dec.illegal = 1'b0; end
            3'b100: begin dec.fu = FU_DIV; dec.op = ALU_DIVW;  dec.illegal = 1'b0; end
            3'b101: begin dec.fu = FU_DIV; dec.op = ALU_DIVUW; dec.illegal = 1'b0; end
            3'b110: begin dec.fu = FU_DIV; dec.op = ALU_REMW;  dec.illegal = 1'b0; end
            3'b111: begin dec.fu = FU_DIV; dec.op = ALU_REMUW; dec.illegal = 1'b0; end
            default: ;
          endcase
        end else if (funct7 == 7'b0000111) begin
          dec.fu = FU_ALU;
          case (funct3)
            3'b101: begin dec.op = ALU_CZERO_EQZ; dec.illegal = 1'b0; end
            3'b111: begin dec.op = ALU_CZERO_NEZ; dec.illegal = 1'b0; end
            default: ;
          endcase
        end else begin
          dec.fu = FU_ALU;
          case (funct3)
            3'b000: begin
              if (funct7 == 7'b0000000)      begin dec.op = ALU_ADD; dec.illegal = 1'b0; end
              else if (funct7 == 7'b0100000) begin dec.op = ALU_SUB; dec.illegal = 1'b0; end
            end
            3'b001: begin if (funct7 == 7'b0000000) begin dec.op = ALU_SLL; dec.illegal = 1'b0; end end
            3'b101: begin
              if (funct7 == 7'b0000000)      begin dec.op = ALU_SRL; dec.illegal = 1'b0; end
              else if (funct7 == 7'b0100000) begin dec.op = ALU_SRA; dec.illegal = 1'b0; end
            end
            default: ;
          endcase
        end
      end
      // -------------------------------------------------------------------
      OP_AMO: begin
        dec.fu       = FU_LSU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rd_type  = RT_INT;
        dec.rd_used  = 1'b1;
        dec.rs2_type = RT_INT;
        dec.rs2_used = 1'b1;
        if ((funct3 == 3'b010) || (funct3 == 3'b011)) begin
          dec.imm     = {{(XLEN-5){1'b0}}, funct5};
          dec.is_op32 = (funct3 == 3'b010);   // amo*.w / lr.w / sc.w
          if (funct5 == AMO_CAS) begin
            // amocas: rd carries the value to store, rs2 the expected value
            dec.rs3_used = 1'b1;
            dec.rs3_type = RT_INT;
            dec.rs3      = rd;
          end
          dec.illegal = 1'b0;
          case (funct5)
            AMO_LR:   begin dec.op = LSU_LR;  dec.rs2_used = 1'b0; end
            AMO_SC:   begin dec.op = LSU_SC;  end
            AMO_CAS:  begin dec.op = LSU_AMO; end
            default:  begin dec.op = LSU_AMO; end
          endcase
        end
      end
      // -------------------------------------------------------------------
      OP_FLOAD: begin
        dec.fu       = FU_LSU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rd_type  = RT_FP;
        dec.rd_used  = 1'b1;
        dec.imm      = imm_i;
        case (funct3)
          3'b010: begin dec.op = LSU_FLW; dec.illegal = 1'b0; end
          3'b011: begin dec.op = LSU_FLD; dec.illegal = 1'b0; end
          default: ;
        endcase
      end
      OP_FSTORE: begin
        dec.fu       = FU_LSU;
        dec.rs1_type = RT_INT;
        dec.rs1_used = 1'b1;
        dec.rs2_type = RT_FP;
        dec.rs2_used = 1'b1;
        dec.imm      = imm_s;
        case (funct3)
          3'b010: begin dec.op = LSU_FSW; dec.illegal = 1'b0; end
          3'b011: begin dec.op = LSU_FSD; dec.illegal = 1'b0; end
          default: ;
        endcase
      end
      // -------------------------------------------------------------------
      OP_FP: begin
        dec.fu        = FU_FPU;
        dec.rs1_type  = RT_FP;
        dec.rs1_used  = 1'b1;
        dec.rs2_type  = RT_FP;
        dec.rs2_used  = 1'b1;
        dec.rd_type   = RT_FP;
        dec.rd_used   = 1'b1;
        dec.is_fp_fmt_d = (fmt == 2'b01);
        case (funct5)
          5'b00000: begin dec.op = FPU_ADD;  dec.illegal = 1'b0; rm_used = 1'b1; end
          5'b00001: begin dec.op = FPU_SUB;  dec.illegal = 1'b0; rm_used = 1'b1; end
          5'b00010: begin dec.op = FPU_MUL;  dec.illegal = 1'b0; rm_used = 1'b1; end
          5'b00011: begin dec.op = FPU_DIV;  dec.illegal = 1'b0; rm_used = 1'b1; end
          5'b01011: begin
            dec.op       = FPU_SQRT;
            dec.rs2_used = 1'b0;
            dec.illegal  = 1'b0;
            rm_used      = 1'b1;
            // fsqrt has no second operand: a non-zero rs2 field is reserved
            if (rs2 != 5'd0) dec.illegal = 1'b1;
          end
          5'b00100: begin
            dec.rs2_used = 1'b1;
            case (funct3)
              3'b000: begin dec.op = FPU_SGNJ;  dec.illegal = 1'b0; end
              3'b001: begin dec.op = FPU_SGNJN; dec.illegal = 1'b0; end
              3'b010: begin dec.op = FPU_SGNJX; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          5'b00101: begin
            case (funct3)
              3'b000: begin dec.op = FPU_MIN; dec.illegal = 1'b0; end
              3'b001: begin dec.op = FPU_MAX; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          5'b10100: begin
            dec.rd_type  = RT_INT;
            case (funct3)
              3'b010: begin dec.op = FPU_EQ; dec.illegal = 1'b0; end
              3'b001: begin dec.op = FPU_LT; dec.illegal = 1'b0; end
              3'b000: begin dec.op = FPU_LE; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          5'b01000: begin
            dec.rs2_used = 1'b0;
            rm_used      = 1'b1;
            // fcvt.s.d carries rs2 = 00001 (source double) and fcvt.d.s carries
            // rs2 = 00000 (source single); anything else is reserved
            if (fmt == 2'b00) begin
              dec.op          = FPU_CVT_S_D;
              dec.is_fp_fmt_d = 1'b1;
              dec.illegal     = (rs2 != 5'b00001);
            end else if (fmt == 2'b01) begin
              dec.op          = FPU_CVT_D_S;
              dec.is_fp_fmt_d = 1'b0;
              dec.illegal     = (rs2 != 5'b00000);
            end
          end
          5'b11000: begin
            // fp -> integer
            dec.rd_type  = RT_INT;
            dec.rs2_used = 1'b0;
            rm_used      = 1'b1;
            case (rs2)
              5'b00000: begin dec.op = FPU_CVT_S_W;  dec.illegal = 1'b0; end
              5'b00001: begin dec.op = FPU_CVT_S_WU; dec.illegal = 1'b0; end
              5'b00010: begin dec.op = FPU_CVT_S_L;  dec.illegal = 1'b0; end
              5'b00011: begin dec.op = FPU_CVT_S_LU; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          5'b11010: begin
            // integer -> fp
            dec.rs1_type = RT_INT;
            dec.rs2_used = 1'b0;
            rm_used      = 1'b1;
            case (rs2)
              5'b00000: begin dec.op = FPU_CVT_W_S;  dec.illegal = 1'b0; end
              5'b00001: begin dec.op = FPU_CVT_WU_S; dec.illegal = 1'b0; end
              5'b00010: begin dec.op = FPU_CVT_L_S;  dec.illegal = 1'b0; end
              5'b00011: begin dec.op = FPU_CVT_LU_S; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          5'b11100: begin
            // fmv.x.w / fclass
            dec.rd_type  = RT_INT;
            dec.rs2_used = 1'b0;
            case (funct3)
              3'b000: begin dec.op = FPU_MV_X_F; dec.illegal = 1'b0; end
              3'b001: begin dec.op = FPU_CLASS;  dec.illegal = 1'b0; end
              default: ;
            endcase
            // both encodings carry rs2 = 00000
            if (rs2 != 5'd0) dec.illegal = 1'b1;
          end
          5'b11110: begin
            // fmv.w.x / fmv.d.x: funct3 and rs2 are both fixed to zero
            dec.rs1_type = RT_INT;
            dec.rs2_used = 1'b0;
            dec.op       = FPU_MV_F_X;
            dec.illegal  = !((funct3 == 3'b000) && (rs2 == 5'd0));
          end
          default: ;
        endcase
        // The static rounding mode travels in imm[2:0]; the core substitutes
        // frm when the instruction asks for the dynamic mode (111).
        if (rm_used) dec.imm = XLEN'(funct3);
        if (!fmt_ok || (rm_used && !rm_ok)) dec.illegal = 1'b1;
      end
      OP_FMADD, OP_FMSUB, OP_FNMSUB, OP_FNMADD: begin
        dec.fu        = FU_FPU;
        dec.rs1_type  = RT_FP;
        dec.rs2_type  = RT_FP;
        dec.rs3_type  = RT_FP;
        dec.rs1_used  = 1'b1;
        dec.rs2_used  = 1'b1;
        dec.rs3_used  = 1'b1;
        dec.rd_type   = RT_FP;
        dec.rd_used   = 1'b1;
        dec.is_fp_fmt_d = (fmt == 2'b01);
        // RISC-V: FMADD = a*b+c, FMSUB = a*b-c, FNMSUB = -(a*b)+c,
        // FNMADD = -(a*b)-c; the FPU_* names follow gpu_pkg.sv
        case (opcode)
          OP_FMADD:  dec.op = FPU_FMA;
          OP_FMSUB:  dec.op = FPU_FMS;
          OP_FNMSUB: dec.op = FPU_FNMA;
          default:   dec.op = FPU_FNMS;   // OP_FNMADD
        endcase
        // the fused multiply-adds carry the rounding mode in funct3
        dec.imm     = XLEN'(funct3);
        dec.illegal = !(fmt_ok && rm_ok);
      end
      // -------------------------------------------------------------------
      OP_MISC: begin
        if (funct3 == 3'b000) begin
          dec.fu      = FU_LSU;
          dec.op      = LSU_FENCE;
          dec.illegal = 1'b0;
        end
      end
      OP_SYSTEM: begin
        if (funct3 != 3'b000) begin
          dec.fu       = FU_CSR;
          dec.op       = {3'b0, funct3};
          dec.rd_type  = RT_INT;
          dec.rd_used  = (rd != 5'd0);
          dec.rs1_type = RT_INT;
          dec.rs1_used = (funct3[1:0] != 2'b11);  // immediate forms use uimm
          dec.uimm_used = (funct3[1:0] == 2'b11);
          dec.uimm     = rs1;
          dec.imm      = {{(XLEN-12){1'b0}}, instr[31:20]};
          dec.is_csr   = 1'b1;
          dec.illegal  = 1'b0;
        end
      end
      // -------------------------------------------------------------------
      OP_CUSTOM0: begin
        case (funct7)
          7'b0000000: begin
            dec.fu      = FU_WARP;
            dec.is_warp = 1'b1;
            dec.imm     = {{(XLEN-3){1'b0}}, funct3};
            case (funct3)
              3'b000: begin  // tmc
                dec.op       = WOP_TMC;
                dec.rs1_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.illegal  = 1'b0;
              end
              3'b001: begin  // wspawn
                dec.op       = WOP_WSPAWN;
                dec.rs1_type = RT_INT;
                dec.rs2_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.rs2_used = 1'b1;
                dec.illegal  = 1'b0;
              end
              3'b010: begin  // split / split_n
                dec.op       = WOP_SPLIT;
                dec.rs1_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.rd_type  = RT_INT;
                dec.rd_used  = 1'b1;
                dec.imm      = {{(XLEN-1){1'b0}}, rs2[0]};  // negate flag
                dec.illegal  = 1'b0;
              end
              3'b011: begin  // join
                dec.op       = WOP_JOIN;
                dec.rs1_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.illegal  = 1'b0;
              end
              3'b100: begin  // barrier
                dec.op       = WOP_BARRIER;
                dec.rs1_type = RT_INT;
                dec.rs2_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.rs2_used = 1'b1;
                dec.illegal  = 1'b0;
              end
              3'b101: begin  // pred / pred_n
                dec.op       = WOP_PRED;
                dec.rs1_type = RT_INT;
                dec.rs2_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.rs2_used = 1'b1;
                dec.imm      = {{(XLEN-1){1'b0}}, rd[0]};  // negate flag
                dec.illegal  = 1'b0;
              end
              3'b110: begin  // async barrier arrive / wait
                dec.op       = WOP_BAR_ASYNC;
                dec.rs1_type = RT_INT;
                dec.rs2_type = RT_INT;
                dec.rs1_used = 1'b1;
                dec.rs2_used = 1'b1;
                dec.rd_type  = RT_INT;
                dec.rd_used  = (rd != 5'd0);   // rd != 0 selects arrive
                dec.illegal  = 1'b0;
              end
              3'b111: begin  // wsync
                dec.op      = WOP_WSYNC;
                dec.illegal = 1'b0;
              end
              default: ;
            endcase
          end
          7'b0000001: begin
            // vote / shuffle
            dec.fu       = FU_SFU;
            dec.rs1_type = RT_INT;
            dec.rs1_used = 1'b1;
            dec.rd_type  = RT_INT;
            dec.rd_used  = 1'b1;
            dec.imm      = {{(XLEN-3){1'b0}}, funct3};
            case (funct3)
              3'b000: begin dec.op = SFU_VOTE_ALL;    dec.illegal = 1'b0; end
              3'b001: begin dec.op = SFU_VOTE_ANY;    dec.illegal = 1'b0; end
              3'b010: begin dec.op = SFU_VOTE_UNI;    dec.illegal = 1'b0; end
              3'b011: begin dec.op = SFU_VOTE_BALLOT; dec.illegal = 1'b0; end
              3'b100: begin dec.op = SFU_SHFL_UP;     dec.rs2_type = RT_INT; dec.rs2_used = 1'b1; dec.illegal = 1'b0; end
              3'b101: begin dec.op = SFU_SHFL_DOWN;   dec.rs2_type = RT_INT; dec.rs2_used = 1'b1; dec.illegal = 1'b0; end
              3'b110: begin dec.op = SFU_SHFL_BFLY;   dec.rs2_type = RT_INT; dec.rs2_used = 1'b1; dec.illegal = 1'b0; end
              3'b111: begin dec.op = SFU_SHFL_IDX;    dec.rs2_type = RT_INT; dec.rs2_used = 1'b1; dec.illegal = 1'b0; end
              default: ;
            endcase
          end
          default: ;
        endcase
      end
      // -------------------------------------------------------------------
      // CUSTOM1 (0x2B) is deliberately left illegal. Its funct3=0 slot is
      // shared by vx_wgather (funct2 = source lane) and the graphics vx_tex
      // (funct2 = 0), and the toolchain we build against emits vx_tex. Decoding
      // it as a 4x4 transpose would silently write a wrong value into rd, so
      // the whole opcode reports an unsupported instruction instead. See
      // docs/analysis/vx_decode_conformance.md.
      OP_CUSTOM1: begin
        dec.illegal     = 1'b1;
        dec.unsupported = 1'b1;
      end
      default: ;
    endcase
  end

endmodule
