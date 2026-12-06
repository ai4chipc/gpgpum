# FPU 设计说明（`rtl/execution/gpu_fpu.sv`）

> 状态标签：本文描述的逻辑为 **RTL-verified**（Verilator 5.046 仿真 + 独立参考模型差分）。
> 未做综合、时序或门级验证；不得据此声称 synthesis-passed / timing-closed。

## 1. 范围

实现 `spec/isa.md` 要求的 RV64F/D 浮点子集：单精度与双精度的
`fadd/fsub/fmul/fdiv/fsqrt/fma`、比较（`feq/flt/fle`）、分类（`fclass`）、
符号注入与最小/最大（`fsgnj*`、`fmin/fmax`）、单双精度转换（`fcvt.s.d`/`fcvt.d.s`）、
浮点↔整数转换（`fcvt.w/l[su].s/d`、`fcvt.s/d.w/l[su]`），以及 `fcsr` 的 `fflags`/`frm`。

## 2. 结构

| 参数 | 值 | 含义 |
|---|---|---|
| `SW` | 53 | 最宽有效数（double） |
| `WW` | 116 | 宽累加器位宽（`2*SW+10`） |
| `EXT_W` | `SW+3` = 56 | 有效数 + guard + round + sticky 头 |
| `EXP_W` | 16 | 有符号指数位宽 |
| `QW` | `SW+3` = 56 | 除法商 / 开方根寄存器 |

* **单 lane 数据通路 + 逐 lane 迭代**：一条指令的 32 个逻辑线程按 slice 依次送入同一条
  数据通路，结果写回各自的 lane 槽位。面积换吞吐，符合 minimal 配置（4 物理通道）。
* **div/sqrt 共享一个逐位迭代结构**：除法为 restoring division（每次移入一位被除数），
  开方为逐位平方根（每次处理一对 bit），两者共用 `it_*` 寄存器组与同一套取整打包。
* **取整打包只有一处**：`fu_round_pack()` 是所有运算的唯一出口，保证舍入模式、
  tininess 判定与标志位的语义在 add/mul/fma/div/sqrt/转换之间完全一致。

## 3. 接口约定

* 浮点格式通过 `pkt_t.fp_d` 传入（1 = double，0 = single）。
* 舍入模式通过 `pkt_t.imm[2:0]` 传入；`3'b111` 表示"使用 `frm`"，由 core 在发射前替换为
  CSR 的 `frm`。FPU 在**接受包时**锁存该模式，整个指令期间不再改变。
* 单精度值必须 **NaN-box**（高 32 位全 1）；未 box 的值按 NaN 处理并置 `NV`（由 core 的
  FLW 路径保证写入时已 box）。
* **CSR↔FPU 互锁**：FPU 在 `csr_wb_valid` 时不接受新包；CSR 访问 `0x001`/`0x002`/`0x003`
  （`fflags`/`frm`/`fcsr`）时等待 FPU 空闲。
* `fflags` 只累加**活跃 lane** 的标志，且只增不清；软件显式写 `fflags`/`fcsr` 的同一拍
  以软件写为准（这是唯一会丢弃累加标志的情形）。

## 4. 舍入与标志约定

| 模式 | 编码 | 行为 |
|---|---|---|
| RNE | 0 | 就近舍入，偶数优先 |
| RTZ | 1 | 向零截断 |
| RDN | 2 | 向 −∞ |
| RUP | 3 | 向 +∞ |
| RMM | 4 | 就近舍入，最大幅度优先 |

标志位：`NV=0x10`、`DZ=0x08`、`OF=0x04`、`UF=0x02`、`NX=0x01`。

* **tininess 判定为 after-rounding**：先按无界指数舍入，再判断结果是否落入次正规范围。
* **溢出**按舍入模式选择 `±inf` 或 `±maxnorm`（RTZ 恒取 maxnorm；RDN 对正数、RUP 对负数
  取 maxnorm），同时置 `OF` 与 `NX`。
* **fp→int 越界**只置 `NV`，不置 `NX`；NaN → fp→int 取最大正值。
* 32 位整数结果在 RV64 上**符号扩展**到 64 位。

## 5. 关键论证

### 5.1 加法路径：截断值相等时 sticky 不可能不同

`FPU_ADD/FPU_SUB` 把两个操作数对齐到宽累加器：

```systemverilog
ma = {1'b0, a.m, {(WW-SW-1){1'b0}}};   // a.m 位于 bit[WW-2 : WW-SW-1]
ea = a.e - exp_t'(WW-SW-1);           // 累加器 LSB 的权重
em = (ea > eb) ? ea : eb;
sa = fu_shr(ma, EXP_W'(em - ea));     // bit WW = 是否有 bit 被移出窗口
sb = fu_shr(mb, EXP_W'(em - eb));
```

**结论**：若 `sa[WW-1:0] == sb[WW-1:0]`，则 `sa[WW] == sb[WW]`。

**论证**（不失一般性设 `ea >= eb`，`d = ea - eb`）：

1. `d = 0` 时两个操作数都不移位，`sa[WW] = sb[WW] = 0`，结论成立。
2. `d >= 1` 时 `sa = ma`（不移位，故 `sa[WW] = 0`），`sb = mb >> d`。
3. `fu_unpack()` 保证非零有限操作数的 `m != 0`，因此 `ma = m_a * 2^(WW-SW-1)` 的最低置位
   位于 bit `WW-SW-1` = 62（单精度操作数的 `m` 低 29 位恒为 0，最低置位更高）。
4. 由 `sa[WW-1:0] == sb[WW-1:0]` 得 `mb >> d` 的最低置位同样 >= 62，因此 `mb` 的最低置位
   >= 62 + d >= 63 > 0。右移 `d` 位不会把任何置位移出 bit 0，故 `sb[WW] = 0`。
5. 于是 `sa[WW] = sb[WW] = 0`。

因此 `wr == 0` 且 `stk_r == 1`（截断值相等但 sticky 不同）在加法路径**不可达**；
相等幅度、异号相加的结果要么是精确零（`stk_r == 0`，走 `fu_round_pack` 的精确零分支），
要么两个操作数在累加器里就已经不等。

### 5.2 `fu_round_pack()` 的 `w == 0 && stk_in` 分支

```systemverilog
if (w == '0) begin
  if (!stk_in) return {5'd0, fu_zero(s, dbl)};
  inc = (rm == RM_RDN) ? s : ((rm == RM_RUP) ? ~s : 1'b0);
  return {FL_NX | FL_UF, fu_zero(s, dbl) | {63'd0, inc}};
end
```

含义：宽累加器为 0，但调用者报告"窗口以下还有非零位"，即精确值严格大于 0 而小于一个
累加器 LSB（`2^e`）。该分支给出的结果只可能是 `±0` 或 `±最小次正规数`，并置 `NX|UF`。

**该分支的舍入判定只在"精确值 < 最小次正规数的一半"时正确**（RNE/RMM 舍到 0；RDN 对负数、
RUP 对正数舍到最小次正规数）。对加法路径，由 §5.1 该分支不可达；对除法/开方路径，
`it_w == 0` 要求商/根为 0，而非零被除数（或非零被开方数）在归一化后商/根的最高位必为 1，
因此该分支同样是防御性的。

**残余风险**：这是一个防御性分支，其正确性依赖"调用者的指数记账使累加器 LSB 不超过
`2^-1075`（double）"这一前提。随机测试（§6）覆盖了大量次正规与极小值用例且 0 mismatch，
但未对该分支单独做可达性断言；若后续改动放宽了归一化，必须重新审视此分支。

### 5.3 tininess 判定

tininess 在 `bx == 0` 时需要一个"无界指数"的第二次舍入（`extu`/`stku`/`incu`），
因为只有当结果恰处于边界时，先舍入再判 tininess 与先判 tininess 再舍入才会不同。
这带来第二套舍入逻辑，面积代价见 §7。

## 6. 验证

| 项目 | 结果 |
|---|---|
| `sim/verilator/fpu_tb/` 随机测试台 | 3 种子 × 127,200 包 = **381,600 包，0 mismatch** |
| 参考模型 `tools/refmodel/fpu_ref.py` | 精确 IEEE-754（有理数算术 + 单次舍入），与单元测试共用 |
| Core 级 ISA 测试 | `t21_fp_arith`、`t22_fp_cmp`、`t23_fp_modes` 全部通过 |
| 编码一致性 | FP 编码用 `llvm-mc -triple=riscv64 -mattr=+f,+d` 实测核对 |

参考模型按规范独立编写（不参照 RTL），因此"RTL 与参考模型一致地错"的盲区由
`llvm-mc` 编码核对与 `fpu_ref.py` 的精确有理数算术共同覆盖。

## 7. 已知限制与 Phase 5 风险

* **单 lane 串行**：一条 32 线程指令要占用 32 个数据通路周期，吞吐受限于此。
  4 物理通道下 FPU 是明显的吞吐瓶颈。
* **add/mul/fma 为单拍组合逻辑**：宽累加器 116 位 + 归一化 + 取整打包的组合深度很大，
  Phase 5 综合时很可能成为关键路径，需要考虑多周期或流水化。
* **tininess 的第二套舍入逻辑**（§5.3）增加面积。
* **div/sqrt 逐位迭代**：延迟为 `QW`（除法）/ 约 `SW/2`（开方）个周期，
  且与其它运算共用同一数据通路，无法与之重叠。
* 上述三项在 Phase 5/8 的综合与物理实现中需要重新评估；本文不对面积/时序做任何声明。