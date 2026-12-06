# Phase 3 验证报告：最小可综合 SIMT Core + RISC-V ISA Test

> 状态标签：本文所有结果均为 **RTL-verified**（Verilator 5.046 仿真）。
> 未进行综合、布局布线、时序收敛或门级验证；不得据此声称 synthesis-passed / timing-closed / tapeout-ready。

## 1. 范围

依据 `docs/project_spec.md` §25 Phase 3：「实现最小可综合 SIMT Core，运行 RISC-V ISA Test」。

配置：`configs/minimal.json`（1 core、4 warp、32 逻辑线程/warp、4 物理执行通道、8 slice、
SHARED_MEMORY_SIZE=16384、MEMORY_DATA_WIDTH=256、DIVERGENCE_STACK_DEPTH=8）。

## 2. 交付的原创 RTL（5,636 行，29 个文件）

| 目录 | 模块 |
|---|---|
| `rtl/common/` | `gpu_pkg.sv`（类型/常量/控制记录）、`gpu_fifo.sv` |
| `rtl/technology/generic/` | `gpu_sram_1rw/1r1w/2rw/2r1w.sv`、`gpu_regfile_lane.sv`、`gpu_cache_data/tag.sv` |
| `rtl/core/` | `gpu_fetch`、`gpu_decode`、`gpu_issue`、`gpu_operand_collector`、`gpu_scoreboard`、`gpu_regfile`、`gpu_writeback`、`gpu_thread_state`、`gpu_core` |
| `rtl/execution/` | `gpu_alu`、`gpu_mul`、`gpu_div`、`gpu_sfu`、`gpu_warp_ctrl`、`gpu_csr` |
| `rtl/memory/` | `gpu_lsu`（含合并器与原子操作）、`gpu_smem`（bank 化共享内存 + bank 处原子操作） |
| `rtl/control/` | `gpu_cmdproc`（DCR 启动）、`gpu_barrier` |
| `rtl/top/` | `gpu_top` |

## 3. 验证方法

1. **Lint**：`scripts/lint_rtl.sh minimal`（Verilator `--lint-only -Wall`）。
2. **RTL 仿真**：`sim/verilator/run_sim.sh`，自建 Verilator 5.046（`$HOME/tools/verilator-5.046`）。
3. **独立功能参考模型**：`tools/refmodel/gpgpu_ref.py`（Python ISA 解释器，按 `spec/isa.md`、
   `spec/abi.md`、`spec/memory_model.md` 编写，不参照 RTL），`tools/refmodel/compare.py` 逐字比较
   RTL 与参考模型导出的内存窗口。
4. **编码一致性检查**：`scripts/check_amo_encodings.py` 用 `docs/analysis/amo_encodings.json`
   （pinned `llvm-vortex` 的 `llvm-mc -show-encoding` 实测输出）核对 `rtl/common/gpu_pkg.sv` 的
   `AMO_*` 常量与参考模型语义。差分测试无法发现「RTL 与参考模型同时误读编码」的错误，
   这一步专门覆盖该盲区。
5. **探针测试**：每个操作/访问形式占一个独立的 8 字节结果槽（`tid << 12` 偏移使只有 thread 0
   落在 dump 窗口），差分结果直接指明出错指令。

## 4. 实测结果

### 4.1 Lint

```text
scripts/lint_rtl.sh minimal  ->  exit=0, 0 errors
38 warnings: 23 WIDTHTRUNC + 15 WIDTHEXPAND（位宽风格警告；无锁存器、无组合环）
```

### 4.2 ISA 测试（`tests/isa/run_tests.sh minimal`）

```text
amo encoding check: 21 entries match llvm-mc and the specification
passed=17 failed=0    all tests passed
```

| 测试 | 覆盖内容 | cycles | minstret |
|---|---|---:|---:|
| `t01_arith` | 基础算术 | 128 | 10 |
| `t02_alu` | ALU 全操作 | 1235 | 105 |
| `t03_mem` | 访存 | 1393 | 67 |
| `t04_muldiv` | M 扩展乘除 | 7159 | 76 |
| `t05_branch` | 分支/跳转（warp-uniform） | 419 | 33 |
| `t06_csr` | CSR 读写 | 1092 | 93 |
| `t07_storeload` | 存储-加载次序 | 338 | 22 |
| `t08_divzero` | 除零语义 | 3615 | 40 |
| `t09_aluops` | 32 个 ALU/M 操作各占一槽 | 2485 | 80 |
| `t10_muldivops` | 32 个乘除操作各占一槽 | 10785 | 88 |
| `t11_csrs` | 27 个 CSR 读各占一槽 | 2001 | 60 |
| `t12_csrwrites` | csrw/csrs/csrc/csrrw/csrrs/csrrc 及立即数形式 | 1160 | 50 |
| `t13_atomics` | AMO add/swap/xor/and/or/min/max/minu/maxu + LR/SC + 32 位变体（全局内存） | 1936 | 77 |
| `t14_smem` | CTA local-memory aperture（CSR 0xCDF）+ bank 处原子操作 | 1707 | 82 |
| `t15_multiwarp` | 2 warp/CTA（BLOCK_X=64）、`vx_bar` 屏障、跨 warp 共享内存可见性 | 664 | 54 |
| `t16_divergence` | `vx_split_n`/`vx_split`/`vx_join`、嵌套分歧、`vx_pred` 谓词状态、空路径 | 710 | 57 |
| `t17_smemops` | 共享内存逐访问形式探针（26 槽：子字读写、邻居可见性、全部 AMO、amocas、LR/SC、字节合并） | 4489 | 153 |

## 5. 本阶段发现并修复的真实缺陷

以下缺陷均由差分测试或编码一致性检查暴露，根因均已定位并修复：

| # | 位置 | 根因 |
|---|---|---|
| 1 | `gpu_operand_collector.sv` | `rf_data` 组合接到包输出，而寄存器堆读数据在请求后一周期才有效；功能单元反压时包内操作数变成 0。修复：新增寄存级 B |
| 2 | `gpu_regfile_lane.sv` | x0 强制未按 `rd_en` 门控，无请求时 `rd_reg=0` 会清掉 SRAM 仍保持的正确数据 |
| 3 | `gpu_decode.sv` | `dec.is_op32` 从未赋值，所有 W 指令按 64 位执行且不符号扩展，`amo*.w` 宽度错 |
| 4 | `gpu_lsu.sv` | `mem_req.valid`/`smem_req_valid` 未用 `leader_valid` 门控，合并结束时会发出 `be=0` 伪事务 |
| 5 | `gpu_div.sv` | `dvd0_q` 存的是符号归一化后的操作数，`REMW` 除零返回错误值 |
| 6 | `gpu_div.sv` | `op32` 时 32 次迭代从 `dv[63]` 消费操作数高 32 位 |
| 7 | `gpu_alu.sv` | 32 位右移按 64 位操作数移位后再符号扩展 |
| 8 | `gpu_csr.sv` | `CSRRS`/`CSRRC` 被当成整体覆盖写入 |
| 9 | `gpu_lsu.sv` | 对齐检查把 `imm`（AMO 指令里承载 funct5）加到地址上，导致 `amoswap/amomin/amomax` 等误报 `ERR_MISALIGNED` |
| 10 | `gpu_smem.sv` | 写请求不产生响应，LSU 在 `ST_WAIT` 永久等待（测试挂死） |
| 11 | `gpu_smem.sv` | 每个 bank 只有 32 位宽，而一拍（32 字节）内属于同一 bank 的字不止一个，读回数据错位 |
| 12 | `gpu_smem.sv` | 响应数据比 `rsp_valid` 晚一拍（多一级寄存） |
| 13 | `gpu_pkg.sv` + 参考模型 | `AMO_AND`/`AMO_OR` 的 funct5 与 RISC-V 标准相反（标准：`amoor`=01000、`amoand`=01100）。RTL 与参考模型同错，差分测试无法发现；已由 `scripts/check_amo_encodings.py` 覆盖 |
| 14 | 参考模型 | `amomin`/`amomax` 用 `sext()` 返回的无符号位模式做比较，实际是无符号比较 |
| 15 | `scripts/gen_config.py` | `DIV_STACK_W = clog2(8) = 3` 无法表示深度 8，`DIV_W'(DIV_DEPTH)` 截断为 0，第一次 `vx_split` 即误报栈满 |
| 16 | `gpu_core.sv` + 参考模型 | `vx_split` 的 token 只写给 path A（RTL 只发 slice 0，`lmask` 仅 4 位），parked 的 path B 在 `vx_join` 时取不到 token。修复：合成写回改为遍历所有 slice 的序列器，token 写给 split 时的全部活跃线程 |
| 17 | 参考模型 | 屏障没有轮次概念，同一 barrier id 第二次使用时旧轮次的等待者被新轮次拖住 → 死锁。修复：加入 generation 计数 |
| 18 | `gpu_core.sv` | `gpu_csr` 使用线程状态的控制队列读端口（索引为 `cq_out.warp`），多 warp 时 `tid`/活跃掩码取错 warp。修复：为 CSR 单元增加专用读端口 |
| 19 | `gpu_div.sv` | 组合块内 `if` 分支里声明的变量未在所有路径赋值，Verilator 推断出锁存器 |

## 6. 设计决定与规范对应

* **共享内存原子操作**（`spec/memory_model.md` §2.3 要求「在 bank 处完成，不得转发到 L2」）：
  `gpu_smem` 对 AMO 请求执行「一拍读 + 一拍写」，写回期间 `req_ready` 拉低，因此读改写之间
  不会插入其他请求。`t14_smem`/`t17_smemops` 覆盖全部 11 种 AMO、`amocas`、LR/SC 与 8 通道
  写同一字不同字节的字节使能合并。
* **bank 交织**（§2.3）：beat word `w` 位于 bank `w mod SMEM_BANKS`、bank 行内位置 `w / SMEM_BANKS`，
  一拍访问全部 bank，因此「覆盖所有 bank 且字互不相同」的访问无冲突。
* **split/join 语义**由 pinned LLVM 后端实测输出确认（`clang -O2 -S` 对分歧 if/else 生成
  `vx_split_n` + 掩码内一致的条件分支 + `vx_join`，`vx_join` 在 phase 0 且 path B 非空时
  切到 path B 并回到 split 之后的 PC）。`t16_divergence` 采用同一形状。
* **分歧分支**视为程序错误（`ERR_DIVERGENT`）：掩码内不一致的分支必须先用 `vx_split`/`vx_join` 拆分。

## 7. 已知偏差与未实现项（如实记录）

| 项 | 状态 |
|---|---|
| 浮点运算（F/D 扩展） | **未实现**。issue 阶段对 FP 指令报 `ERR_UNSUPPORTED` 并停机；参考模型同样拒绝。`docs/project_spec.md` §5 要求浮点运算，计划在 Phase 6/7 之前补齐 `rtl/execution/gpu_fpu.sv` |
| 空掩码路径 | 仍逐条执行（功能正确、无副作用），违反 `spec/isa.md` §4.3「空路径不得占用 issue slot」的性能条款 |
| PC 位宽 | `pkt_t.pc`/`ibuf_pc`/`activate_pc` 为 32 位，地址空间被限制在 4 GiB，与 `MEM_ADDR_WIDTH=48` 不一致 |
| 寄存器堆实现 | 两份复制的 2R1W 阵列；ORFS FakeRAM 只有 1RW 且无 GDS，Phase 5/8/10 需要双端口宏或 1RW 变体 |
| LR/SC 保留 | core-local；本版本单 CTA/core，跨核保留未实现 |
| 共享内存原子性 | 依赖单一 LSU 串行化；多核共享同一 smem 未实现 |
| `aq`/`rl` 位 | 被忽略（测试使用 `aq=rl=0`） |
| 启动路径 | 仅实现 DCR 启动；真实内核使用 `vx_spawn_threads` + `vx_wspawn` + `MSCRATCH` 指针，Phase 4 需新增兼容启动路径 |
| CUSTOM1(0x2B) | 整体 illegal；`vx_vote_all` 在 CUSTOM0 funct7=1；`vx_shfl_*`/`vx_wgather`/`vx_tex` 未实现 |
| 缓存 / 互连 / PMU | 未实现（Phase 6） |
| 综合与物理实现 | 未进行（Phase 5/8） |

## 8. 复现

```bash
# EDA 服务器
cd /tmp/gpgpu-sim && git fetch -q origin main && git reset -q --hard origin/main
export VERILATOR=$HOME/tools/verilator-5.046/bin/verilator
export OBJCACHE=""
bash scripts/lint_rtl.sh minimal
bash tests/isa/run_tests.sh minimal
```

单条测试的跟踪开关：`+TRACE_ISSUE +TRACE_CTRL +TRACE_FU +TRACE_WB +TRACE_RF +TRACE_MEM`。
