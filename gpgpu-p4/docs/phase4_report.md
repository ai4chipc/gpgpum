# Phase 4 报告：打通 CuPBoP → 原创 RTL 的 CUDA VecAdd 执行链路

> 状态标签：本文所有功能结果均为 **RTL-verified**（Verilator 5.046 仿真 + 独立参考模型差分 + CPU golden）。
> 未进行逻辑综合、布局布线、时序收敛或门级验证；不得据此声称 synthesis-passed / timing-closed / tapeout-ready。
> 面积、频率、功耗数据本文一概不提供，因为本阶段没有产生任何此类数据。

## 1. 范围

依据 `docs/project_spec.md` §25 Phase 4：「打通 CuPBoP 到原创 RTL 的 CUDA VecAdd 执行链路」。

验收点：**由 pinned CuPBoP-Vortex 工具链编译出的真实 VecAdd 内核映像，在本项目原创 RTL 上执行，
结果与 CPU golden 逐字一致，且与独立参考模型逐字一致。**

配置：`configs/minimal.json`（`XLEN=64`、`NUM_CLUSTERS=1`、`NUM_CORES=1`、`NUM_WARPS=4`、
`THREADS_PER_WARP=32`、`PHYSICAL_EXECUTION_LANES=4`（`NUM_LANES=4`、`SLICES=8`、`SLICE_W=3`）、
`MEMORY_DATA_WIDTH=256`、`MEM_ADDR_WIDTH=48`、`LOCAL_MEM_BASE=0x1FFFF0000`、
`DIVERGENCE_STACK_DEPTH=8`、`NUM_BARRIERS=4`、`EXT_C_ENABLE=0`）。

本阶段提交范围：`8306e5c..fe34c4f`（32 个提交，43 个文件，+4130 / −219 行）。

## 2. 交付物

| 类别 | 文件 | 说明 |
|---|---|---|
| 新增 RTL | `rtl/execution/gpu_fpu.sv`（1136 行） | RV64F/D 浮点单元，单 lane 数据通路 + 逐 lane 迭代 |
| 修改 RTL | `gpu_core` / `gpu_decode` / `gpu_fetch` / `gpu_issue` / `gpu_regfile` / `gpu_operand_collector` / `gpu_thread_state` / `gpu_csr` / `gpu_sfu` / `gpu_lsu` / `gpu_cmdproc` / `gpu_top` / `gpu_pkg` | PC 扩到 XLEN、warp 控制语义、FPU 接入、CSR/SFU 操作数修正 |
| 新增参考模型 | `tools/refmodel/fpu_ref.py`（759 行） | 精确 IEEE-754（有理数算术 + 单次舍入） |
| 修改参考模型 | `tools/refmodel/gpgpu_ref.py`（+250 行） | FP 指令、空路径停泊、round-robin 调度 |
| 新增主机侧驱动 | `tools/host/vecadd_host.py`（406 行） | 内核映像装载、参数块、设备缓冲、CPU golden、参考模型命令行 |
| 新增测试台 | `sim/verilator/fpu_tb/{gpu_fpu_tb.sv,run_fpu_tb.sh}` | FPU 随机差分测试台 |
| 新增 ISA 测试 | `t18_highaddr`、`t19_wspawn`、`t20_wspawn_one`、`t21_fp_arith`、`t22_fp_cmp`、`t23_fp_modes`、`t24_empty_path`、`t25_csr_mask` | 8 项新测试（t15/t16 同步修改） |
| 新增脚本 | `tests/isa/bin2sparse.py`、`tests/bench/run_vecadd.sh` | 稀疏映像生成、VecAdd 端到端 + 参考模型交叉检查 |
| 规范更新 | `spec/isa.md` §4.3 | 空路径停泊规则（3 条 normative 条款） |
| 文档 | `docs/analysis/fpu_design.md` | FPU 结构、舍入约定、关键论证、Phase 5 风险 |

## 3. 真实内核启动契约（全部为实测，非推测）

以下事实来自 `results/toolchain/vecadd.disasm.txt`（pinned 工具链输出）与服务器上的 RTL 仿真跟踪。

### 3.1 启动路径

* 硬件侧只实现 **DCR 启动**：`DCR_BLOCK_SIZE=32`、`DCR_BLOCK_DIM=32,1,1`、`DCR_GRID_DIM=1,1,1`、
  `DCR_STARTUP_ADDR=0x180000000`、`DCR_STARTUP_ARG=0x100000`。
* 内核自己负责把其余 warp 拉起来：`_start`（`0x180000050`）执行 `vx_tmc 1`，因此 `main`
  （`0x18000014c`）与 `vx_spawn_threads`（`0x180001fc4`）**全程单线程运行**；
  `vx_spawn_threads` 在 `0x180002288` 用 `csrrw zero,mscratch,a5`（`a5 = sp+8`）把 spawn 参数块指针写入 `MSCRATCH`，
  随后 `vx_wspawn` 拉起其余 warp，被拉起的 warp 通过继承的 `MSCRATCH` 找到参数块。
* `process_threads`（`0x180001c78`）读取 `wspawn_threads_args_t`：
  `callback@0`、`arg@8`、`all_tasks_offset@16`、`remain_tasks_offset@20`、`warp_batches@24`、`remaining_warps@28`，
  循环条件为 `start_task_id < end_task_id`。
* `init_regs`（`0x180000094`）计算 `sp = 0xFF800000 - mhartid*0x4000`、
  `tp = 0x180003150 + mhartid*0x48`。

### 3.2 内核体

`vectorAddPKfS0_Pfi_wrapper` 位于 `0x180000278`。其循环体 `0x1800002bc`–`0x18000030c` 共 21 条指令，
其中 4 条为 CUSTOM0 控制指令（用 `docs/analysis/vx_encodings.md` 的 llvm-mc 实测编码表脚本解码）：

| 地址 | 机器码 | 解码 |
|---|---|---|
| `0x180000288` | `0x0017260b` | `vx_split_n a2, a4`（外层：按 `tid < block_size` 分歧，token → `a2`） |
| `0x1800002bc` | `0x0003b00b` | `vx_join t2`（内层 join） |
| `0x1800002cc` | `0x0053d08b` | `vx_pred_n t2, t0`（`t0` = `csrrs t0,0xcc4,zero` 读到的活跃线程掩码） |
| `0x1800002e0` | `0x001ea38b` | `vx_split_n t2, t4`（内层：按 `idx < n` 分歧，token → `t2`） |
| `0x180000310` | `0x0006300b` | `vx_join a2`（外层 join） |

浮点部分为 `flw fa4,0(t4)` / `flw fa3,0(t4)` / `fadd.s fa4,fa4,fa3` / `fadd.s fa4,fa4,fa5`（`fa5 = 0.0f`）/ `fsw fa4,0(t3)`，
即 `c[i] = a[i] + b[i] + 0.0f`。第 4 个内核参数为模板标量 `0`。

### 3.3 设备内存布局（flat 16 MiB 窗口）

| 区域 | 地址 | 说明 |
|---|---|---|
| kargs | `0x100000` | 112 字节，`grid=(32,1,1) block=(32,1,1) n=1024` |
| a | `0x200000` | 1024 个 float |
| b | `0x210000` | 1024 个 float |
| c | `0x220000` | 1024 个 float，**预填 sentinel `0xDEADBEEF`** |
| 退出码邮箱 | `0x8348` | 期望 `0x00000000` |

稀疏区（33 页）：程序 `0x180000000..0x180003100`（12544 字节）、
TLS `0x180003150 + 128×0x48`、栈 `0xffd80000..0xfff80000`（128 线程 × `0x4000`）。

payload 长度取 `_edata - min_vma` = 12544 字节；vxbin 尾部 36 字节 `VXLAYOUT` footer **不加载**。

## 4. FPU

设计说明见 `docs/analysis/fpu_design.md`（结构、接口约定、舍入与标志约定、§5 三条关键论证、Phase 5 风险）。
本报告只记录验证结论：

* `sim/verilator/fpu_tb/` 随机差分测试台：3 种子 × 127,200 包 = **381,600 包，0 mismatch**。
* 参考模型 `tools/refmodel/fpu_ref.py` 按 IEEE-754 独立实现（有理数算术 + 单次舍入），不参照 RTL。
* 编码一致性：FP 指令编码用 `llvm-mc -triple=riscv64 -mattr=+f,+d` 实测核对。
* 核心级覆盖：`t21_fp_arith`、`t22_fp_cmp`、`t23_fp_modes` 全部通过。

## 5. 验证方法

1. **Lint**：`scripts/lint_rtl.sh minimal`（Verilator `--lint-only -Wall`）。
2. **ISA 差分**：`tests/isa/run_tests.sh minimal`——每项测试在 RTL 与参考模型上各跑一遍，
   `tools/refmodel/compare.py` 逐字比较导出的内存窗口。
3. **真实内核端到端**：`tests/bench/run_vecadd.sh minimal`——主机驱动装载真实 vxbin 映像，
   RTL 仿真后把 c 缓冲与 CPU golden 逐字比较，再与参考模型逐字比较。
4. **鉴别力验证**：把 RTL 换回修复前版本重跑对应测试，确认测试**确实会失败**（见 §7.2）。
5. **权威源核对**：CSR 号、指令编码用 `VX_types.toml` 与 `llvm-mc` 实测输出，不手算、不凭记忆。

## 6. 实测结果

以下为服务器 `/tmp/gpgpu-sim` 在 `fe34c4f` 上的实测输出。

### 6.1 Lint

```text
scripts/lint_rtl.sh minimal  ->  exit=0
21 warnings = 17 WIDTHTRUNC + 4 WIDTHEXPAND
  16 WIDTHTRUNC  rtl/control/gpu_cmdproc.sv
   1 WIDTHTRUNC  rtl/core/gpu_core.sv
   3 WIDTHEXPAND rtl/control/gpu_barrier.sv
   1 WIDTHEXPAND rtl/core/gpu_core.sv
无锁存器、无组合环、无多驱动
```

21 条全部是位宽风格警告（索引/常量位宽），无功能性问题。

### 6.2 ISA 测试（25 项）

```text
passed=25 failed=0    all tests passed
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
| `t09_aluops` | 32 个 ALU/M 操作各占一槽 | 2523 | 80 |
| `t10_muldivops` | 32 个乘除操作各占一槽 | 10823 | 88 |
| `t11_csrs` | 27 个 CSR 读各占一槽 | 2039 | 60 |
| `t12_csrwrites` | csrw/csrs/csrc/csrrw/csrrs/csrrc 及立即数形式 | 1198 | 50 |
| `t13_atomics` | AMO add/swap/xor/and/or/min/max/minu/maxu + LR/SC + 32 位变体 | 1936 | 77 |
| `t14_smem` | CTA local-memory aperture（CSR 0xCDF）+ bank 处原子操作 | 1707 | 82 |
| `t15_multiwarp` | 2 warp/CTA、`vx_bar` 屏障、跨 warp 共享内存可见性 | 708 | 58 |
| `t16_divergence` | `vx_split_n`/`vx_split`/`vx_join`、嵌套分歧、`vx_pred` 谓词状态、空路径 | 710 | 57 |
| `t17_smemops` | 共享内存逐访问形式探针（26 槽） | 4527 | 153 |
| `t18_highaddr` | **新**：48 位地址空间（稀疏映像，2 页） | 262 | 18 |
| `t19_wspawn` | **新**：`vx_wspawn` + `MSCRATCH` 继承 + warp-local tid | 606 | 53 |
| `t20_wspawn_one` | **新**：`vx_wspawn(1,0)` 的 no-op 语义 | 149 | 12 |
| `t21_fp_arith` | **新**：F/D 加减乘除、开方、fma、转换 | 7152 | 75 |
| `t22_fp_cmp` | **新**：feq/flt/fle、fclass、fsgnj*、fmin/fmax | 2243 | 84 |
| `t23_fp_modes` | **新**：5 种舍入模式、fflags/frm/fcsr、NaN-boxing | 22915 | 53 |
| `t24_empty_path` | **新**：空路径停泊（3 stage，含嵌套 split/join 作鉴别用例） | 593 | 46 |
| `t25_csr_mask` | **新**：CSR 写操作数取自整个 warp 的最高活跃线程（4 stage） | 619 | 50 |

每项测试的 RTL 与参考模型 `minstret` 完全相同。

### 6.3 VecAdd 端到端

```text
TB_RESULT cycles=48449 busy=0 halted=0 err_code=0 err_pc=0000000000000000 \
          err_instr=00000000 cta_done=1 minstret=1714 mem_errors=0 sparse_pages=33
TB_PASS
OK c buffer: 1024 words match the CPU golden
OK exit mailbox: 0x00000000
reference: cta_done=1 minstret=1714 -> build/vecadd/c.ref
MATCH vecadd: 1024 words identical
vecadd end-to-end: PASS
```

**三方一致**：RTL 结果 = CPU golden = 参考模型结果，1024 字逐字相同；
RTL 与参考模型的 `minstret` 都是 1714。

### 6.4 VecAdd 实际执行剖面（`+TRACE_ISSUE +TRACE_CTRL +TRACE_MEM` 实测）

| 项 | 实测值 |
|---|---|
| 参与发射的 warp | warp 0：1177 条；warp 1/2/3：各 179 条（合计 1714 = `minstret`） |
| 控制记录 | `BRANCH`=228、`TMC`=19、`PRED`=36、`SPLIT`=93、`JOIN`=93、`WSPAWN`=4、`WSYNC`=1、`ACTIVATE`=7、`RESUME`=2 |
| 内核体 `0x1800002bc`–`0x18000030c` | 21 条指令，**每条恰好发射 32 次，全部来自 warp 0** |
| `vx_split_n`（外层 `0x180000288`） | 发射 1 次（warp 0） |
| `vx_join`（外层 `0x180000310`） | 发射 1 次（warp 0） |
| c 区域写事务 | 1024 次 lane-store，128 个不同 32 字节 beat 基址，每 beat 8 次；地址范围 `0x220000`–`0x220fe0` |

c 区域共 4096 字节，1024 个字全部被真实改写（预填 sentinel `0xDEADBEEF`，若未改写则比较必然失败）。

**一个必须如实记录的观察**：硬件有 4 个 warp，但**只有 warp 0 执行了向量体内核体**；
warp 1–3 被 `vx_wspawn` 拉起后各执行 179 条指令即退役，从未进入 `vectorAddPKfS0_Pfi_wrapper` 的循环体。
本次运行的有效并发度是 1 个 warp。这不是功能错误（结果正确），但意味着多 warp / 多 CTA 的调度路径
在真实内核上尚未被有效 exercising——列为 Phase 6 的首要事项（见 §8）。

## 7. 本阶段发现并修复的真实缺陷

### 7.1 缺陷清单

| # | 位置 | 根因 | 修复 |
|---|---|---|---|
| 1 | `rtl/core/gpu_thread_state.sv` | `UOP_SPLIT` 时若 `upd_mask == 0`（空路径 A），RTL 与参考模型都让掩码为 0 的 warp 继续逐条执行。嵌套 `vx_split` 因此压入写不进任何线程的 token，随后 `vx_join` 读到陈旧 token → `ERR_DIVSTACK`。违反 `spec/isa.md` §4.3「空路径不得占用 issue slot、不得产生副作用」 | split 时立即执行「匹配 join 会做的事」：`d_ph_q[idx] <= 1'b1`、`mask_q <= mask_q[upd_warp] & ~upd_mask`（= M，掩码不变）、PC 不变；参考模型 `phase = 1 if path_a == 0 else 0`、`warp.mask = path_a if path_a else (m & ~path_a & 0xFFFFFFFF)`。同步更新 `spec/isa.md` §4.3，新增 `t24_empty_path.S` |
| 2 | `rtl/execution/gpu_csr.sv` | CSR 写值 `wval` 从**当前 packet slice** 的 lane 取值，而写提交在 `in_pkt.last`。pinned runtime 的 `main` 以 `vx_tmc 1` 单线程运行，最后一个 slice 无活跃 lane → `wval=0` → `MSCRATCH` 被写成 0 → `process_threads` 读到 `warp_batches`/`remaining_warps`/`all_tasks_offset` 全 0 → `bgeu s0,s1` 直接跳出 → **内核循环体从未执行**（对 a/b/c 区域 0 读 0 写） | 新增 `wval_slice`/`wval_prev_q`/`wval_prev_v_q`，跨 slice 累积，取**整个 warp 的最高活跃线程**（对齐参考模型「按线程升序写、最后一次写胜出」）；`in_pkt.first` 时重置。新增 `t25_csr_mask.S` + `.args` |
| 3 | `rtl/execution/gpu_sfu.sv` | 同类缺陷：广播值 `bc_eff` 只在 `in_pkt.first` 时找活跃 lane，否则回落到陈旧 `bc_q`。影响 `vx_shfl_*` | 改为跨 slice 累积（新增 `bc_slice`/`bc_slice_v`/`bc_have_q`） |
| 4 | `tools/refmodel/gpgpu_ref.py` | `run()` 里 `for w in self.warps` 后有 `break`，与文件头声明的 "scheduled round-robin" 矛盾；被 spawn 的 warp 1–3 从未运行、从未退役，真实内核上抛 `vx_wspawn onto an active warp` | 删除 `break`，严格 round-robin（每轮推进所有 active 且非 waiting 的 warp） |

缺陷 1 与 2 是「RTL 与参考模型一致地错」的典型：差分测试无法发现，是**真实内核执行**暴露的。
这说明 ISA 测试集在「空路径」与「掩码下的 CSR 写」两点上原本没有覆盖——已由 `t24`/`t25` 补上。

### 7.2 鉴别力验证

把 `rtl/execution/gpu_csr.sv` 与 `rtl/execution/gpu_sfu.sv` 换回修复前版本（`git checkout f8af42d -- ...`），
单跑 `t25_csr_mask`：

```text
MISMATCH t25_csr_mask: 35 of 128 words differ
（stage 0 / 2 / 3 的 rtl 结果全为 0）
```

确认 `t25` 对缺陷 2/3 有鉴别力；随后 `git checkout 082ee7a -- ...` 恢复。

## 8. 已知限制、未确证项与未实现项

以下各项**均未解决**，不得在任何报告中声称已解决。

### 8.1 语义未确证

* **`vx_pred` 的架构语义未确证**。实测 `vx_pred` 出现在 join 之前与循环回跳之前，形态像「条件置线程掩码」；
  但若实现为掩码操作，VecAdd 的 `vx_pred_n t2,t0`（`0x1800002cc`）会在全部线程退出时把掩码清 0，
  warp 停泊后永远到不了 `0x180000310` 的 `vx_join a2` → 死循环。当前采用「谓词寄存器、无人消费」的解释
  （`spec/isa.md` §4.3/§4.4）。**这一解释可能是错的**，需要权威源（Vortex 公开文档或 LLVM 后端源码）进一步确证。
* **规范 open questions 未关闭**：KMU DCR 数值、CuPBoP host launch 调用、参数块布局、RVC、stack stride、
  MPM 双映射、local memory aperture 细节。

### 8.2 差分验证盲区

* **`vx_shfl_*` 无差分覆盖**：RTL 已译码实现（`gpu_decode.sv:637-640` → SFU），
  但参考模型 `gpgpu_ref.py:1119` 抛 `vx_shfl_* is not covered by the reference model`。
  因此 §7.1 缺陷 3 的 `bc_eff` 修复**没有任何差分测试覆盖**——只有 `t25` 间接通过 CSR 路径验证了同类跨 slice 累积逻辑。
  Phase 6/7 必须先给参考模型补 `vx_shfl_*` 再声称该路径已验证。
* **`fu_round_pack` 的 `w == 0 && stk_in` 分支**是防御性分支，其舍入判定只在「精确值 < 最小次正规数的一半」时正确。
  加法路径由 `fpu_design.md` §5.1 论证不可达；除法/开方路径要求商/根非零。随机测试未对该分支单独做可达性断言。
* **split 时 `M == 0`**（两条路径都空）在修复后应不可达；若可达则 token 写不进寄存器、join 仍会报错；实现中未特殊处理。

### 8.3 硬件限制

* **有效并发度**：见 §6.4——真实 VecAdd 只用了 1 个 warp。多 warp / 多 CTA 调度、
  多核、缓存与互连均未实现（Phase 6）。
* **记分牌**：warp 退役时清空 pending，若迟到写回落在重新激活之后存在残留冒险（已知限制，本程序不受影响）。
* **寄存器堆**：两份复制的 2R1W 阵列；ORFS FakeRAM 仅 1RW 且无 GDS → Phase 5/8/10 综合需双端口宏或 1RW 变体。
* **FPU**：单 lane 串行（一条 32 线程指令占 32 个数据通路周期）+ add/mul/fma 单拍组合逻辑
  （116 位宽累加器 + 归一化 + 取整打包），Phase 5 综合时很可能成为关键路径；tininess 的第二套舍入逻辑增加面积。
* **LR/SC** 保留为 core-local；`amocas` 的 `aq`/`rl` 位被忽略；多核共享 smem 未实现。
* **CUSTOM1(0x2B)** 整体 illegal；`vx_wgather`/`vx_tex` 未实现；`vx_barrier_expect_tx` 报 `ERR_UNSUPPORTED`。
* **缓存 / 互连 / PMU** 未实现（Phase 6）。

### 8.4 洁净室边界

本项目**不声称完成严格洁净室开发**。核心 GPU RTL 为独立设计；参考与核对只使用了公开文档（`vortex/docs/**`）、
公开软件头文件/源码（`vortex/sw/**`）、`VX_types.toml`、`VX_config.toml`、CuPBoP 软件树与公开 LLVM 后端源码。
未复制或阅读 Vortex RTL（`hw/`）与 SimX（`sim/`）实现。

## 9. 复现

```bash
# EDA 服务器（build-host.example.invalid），在 /tmp 的独立克隆中操作，不干扰共享工作副本
cd /tmp/gpgpu-sim
git fetch -q origin wip/phase4-fpu && git reset -q --hard origin/wip/phase4-fpu
export VERILATOR=$HOME/tools/verilator-5.046/bin/verilator
export OBJCACHE=''

bash scripts/lint_rtl.sh minimal                 # exit=0, 21 warnings
bash tests/isa/run_tests.sh minimal             # passed=25 failed=0
bash tests/bench/run_vecadd.sh minimal          # vecadd end-to-end: PASS
bash sim/verilator/fpu_tb/run_fpu_tb.sh         # 381600 packets, 0 mismatch
```

单条测试的跟踪开关：`+TRACE_ISSUE +TRACE_CTRL +TRACE_FU +TRACE_WB +TRACE_RF +TRACE_MEM +TRACE_CSRPKT`。

## 10. Phase 5 入口

Phase 5 的目标是「使用 Yosys 对最小 GPU 进行真实 ASIC 综合，提前解决综合兼容性」。
本阶段已识别的、直接影响 Phase 5 的事项：

1. 寄存器堆的两份 2R1W 阵列与 ORFS FakeRAM（1RW、无 GDS）不匹配，需双端口宏或 1RW 变体。
2. FPU 的 add/mul/fma 单拍组合路径深度很大，需评估多周期或流水化。
3. Verilator lint 的 21 条位宽警告应在综合前清理，避免 Yosys 报同类问题。
4. `gpu_fpu.sv` 的逐位迭代 div/sqrt 与 `fu_round_pack` 的第二套舍入逻辑需评估面积。
