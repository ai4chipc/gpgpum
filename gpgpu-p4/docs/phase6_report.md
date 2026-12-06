# Phase 6 报告：多 Warp / Shared Memory / Barrier / Atomic / 多 Core 与缓存层次

状态：Phase 6 全部子项完成（6-A 至 6-E）。本报告只写实际运行过的验证；
未做的事在第 7 节列出。

---

## 1. 本阶段交付的 RTL

| 文件 | 作用 | 状态 |
|---|---|---|
| `rtl/control/gpu_cta_dispatch.sv` | 设备级 DCR、grid 遍历、轮询选核 | 新增 |
| `rtl/control/gpu_cta_launch.sv` | 每核 CTA 启动器 | 新增 |
| `rtl/interconnect/gpu_mem_arbiter.sv` | N→1 轮询仲裁 + owner FIFO 顺序路由响应 | 新增 |
| `rtl/memory/gpu_cache_l1.sv` | L1 缓存，同一模块兼作 L1I 与 L1D | 新增 |
| `rtl/memory/gpu_cache_l2.sv` | 共享 L2，一致性点 | 新增 |
| `rtl/monitor/gpu_pmu.sv` | 设备级性能计数器 | 新增 |
| `rtl/top/gpu_top.sv` | 多核顶层 + 缓存层次 + PMU | 重写 |
| `rtl/control/gpu_cmdproc.sv` | 已被 dispatch + launch 取代 | 删除 |

配套非 RTL 交付：

| 文件 | 作用 |
|---|---|
| `spec/microarchitecture.md` | 微架构规范（此前缺失，RTL 注释多处引用） |
| `scripts/check_synth_compat.sh` | slang elaborate + `check -assert` 快速门禁 |
| `tests/isa/t26_multicore.S` / `.args` | 跨核一致性的 ISA 测试 |
| `tools/refmodel/gpgpu_ref.py` | 新增 `--config` / `--cores` / `--num-warps` |
| `tests/isa/run_tests.sh`、`tools/host/vecadd_host.py` | 参考模型改为按配置取参数 |

---

## 2. 架构要点

完整说明见 `spec/microarchitecture.md`。本节只列与 Phase 6 验收相关的决策。

1. **CTA 不跨核。** 共享内存、barrier、CTA 身份都是核内的，跨核迁移需要把这三者
   变成分布式协议。每核一次驻留一个 CTA，`gpu_cta_launch` 的 `start_ready` 在
   CTA 驻留期间为低，这一条就保证了不跨核。
2. **L2 是一致性点。** 所有核都经 L2 访问内存，L2 对每个 store 广播行失效并等所有
   L1 应答后才释放该 store 的响应。同步程序因此不会读到陈旧的 L1 行。
3. **L2 写直达、不写分配。** 内存永远持有最新值，host 与测试平台无需 flush 即可读
   结果，也省掉了脏行回写路径。代价是每个 store 都要一趟内存往返。
4. **全局 AMO 在内存执行**，不在 L2 内。L2 串行化请求，所以内存侧的
   read-modify-write 对其他核是原子的；L2 对 AMO 做与 store 相同的失效广播。
   这样避免在 L2 里复刻一套 AMO 语义（见 `tests/isa/t13_atomics.S` 与测试平台
   `mem_amo`）。
5. **缓存无复位。** SRAM 宏不能单拍清零，所以有效位由硬件 walk 清除：复位后一次，
   每次 kernel launch 再一次（`gpu_cta_dispatch.launch_pulse`）。第二次是必须的，
   因为 host 可能在两次 launch 之间改写内存，而缓存看不到。
6. **替换策略不占 tag 位。** victim = (全局轮转计数 + set) mod WAYS，tag 表项只有
   `{pad, tag, valid}`。
7. **一次一个请求。** L1 与 L2 都不做 miss 流水，状态机简单、响应天然有序，
   仲裁器因此不需要 tag 扩展。代价见第 5 节。

---

## 3. 验证结果（全部为本次实际运行）

### 3.1 Verilator lint

```text
bash scripts/lint_rtl.sh minimal       -> 0 errors, 21 warnings
bash scripts/lint_rtl.sh standard      -> 0 errors, 22 warnings
bash scripts/lint_rtl.sh performance   -> 0 errors, 23 warnings
```

warning 全部是既有的 WIDTHTRUNC / WIDTHEXPAND，没有锁存器、组合环或多驱动。
注意 `scripts/lint_rtl.sh` 不传 `-Wall`，所以它抓不到多驱动与未驱动网络，
这两类问题由 3.4 的门禁负责。

### 3.2 ISA 测试（26 项，含新增 t26_multicore）

```text
bash tests/isa/run_tests.sh minimal    -> passed=26 failed=0
bash tests/isa/run_tests.sh standard   -> passed=26 failed=0
```

`standard` 是 2 核配置，因此这一轮同时验证了多核派发路径。

`t26_multicore` 的实测：

| 配置 | cycles | cta_done | minstret (RTL) | minstret (参考) | 内存比较 |
|---|---:|---:|---:|---:|---|
| minimal（1 核） | 1116 | 2 | 54 | 54 | MATCH 136 words |
| standard（2 核） | 1072 | 2 | 60 | 54 | MATCH 136 words |

RTL 的 `minstret` 在 2 核下比参考模型多 6 条，是 CTA 1 等待标志时多转的几圈自旋；
差分只比较内存窗口，不比较 `minstret`，这是有意的。

**两个 CTA 确实落在不同核**（把 core id 写到比较窗口之外的 0x35000 / 0x35008，
用 `+DUMP_ADDR=0x35000 +DUMP_BYTES=16` 单独导出）：

```text
word0 = 00000000   (CTA 0 -> core 0)
word2 = 00000001   (CTA 1 -> core 1)
```

### 3.3 VecAdd 端到端

```text
bash tests/bench/run_vecadd.sh minimal
TB_RESULT cycles=121192 busy=0 halted=0 err_code=0 err_pc=0000000000000000 \
          err_instr=00000000 cta_done=1 minstret=1714 mem_errors=0 sparse_pages=33
TB_PASS
OK c buffer: 1024 words match the CPU golden
MATCH vecadd: 1024 words identical
```

`minstret=1714` 与 Phase 4 完全一致，`c` 缓冲区 1024 字与参考模型逐字相同，
说明缓存层次没有改变架构语义。

### 3.4 综合兼容性门禁

```text
bash scripts/check_synth_compat.sh minimal /tmp/gpgpu-p6-elab
=== slang elaborate + check: config=minimal exit=0 ===
```

在 ORFS 容器（`openroad/orfs:26Q3-52-gc90beac09`）内用 Yosys 的 slang 前端做
`read_slang` + `hierarchy -check` + `proc` + `opt_expr` + `opt_clean` +
`check -assert`，不做到工艺映射，因此是分钟级而不是小时级。

这个门禁是本阶段新增的，它抓到了 Verilator lint 抓不到的 3 个真实缺陷，见第 4 节。

---

## 4. 本阶段修掉的真实缺陷

| # | 缺陷 | 发现方式 | 后果 |
|---|---|---|---|
| 1 | `gpu_cta_dispatch` 把 `err_code` 无条件驱动为 `ERR_CTA_TOO_BIG`(8) | 回归输出 `err_code=8` 与 `halted=0` 并存 | 每次成功 launch 都上报 CTA 过大错误；Verilator 的 `TB_PASS` 只看 `halted`，所以测试没报失败 |
| 2 | `gpu_mem_arbiter` 在 owner FIFO 满时仍发出请求 | 代码审查 | 请求被内存接受但属主记录丢失，响应可能路由到错误的核 |
| 3 | `gpu_top` 的 `if_rsp_valid` / `dm_rsp_valid` 同时被仲裁器输出端口和本地赋值驱动 | `check -assert` 报 multiple conflicting drivers | Yosys 拒绝综合；Verilator 容忍 |
| 4 | `gpu_cache_l1` 的 `fill_drop_q` 同时被主状态机与失效状态机赋值 | `check -assert` | 同上 |
| 5 | `acc` 在声明之前被使用 | 自查（与 Phase 5 的 `WCTA_BITS` 同类问题） | slang 报 use of undeclared identifier |

第 1 项特别值得记一笔：它是一个**测试判据掩盖掉的缺陷**。`gpu_tb.sv` 只在 `halted`
为真时判失败，所以一个恒为 8 的 `err_code` 可以一直存在而不被发现。修法是把
`err_code` 用错误状态门控，同时在门禁里保留 `check -assert`。

---

## 5. 性能代价与 PMU 实测

### 5.1 周期数

| 版本 | VecAdd cycles | 相对 Phase 4 |
|---|---:|---:|
| Phase 4（无缓存，直连内存） | 48449 | 1.00× |
| Phase 6-B 首次接入缓存 | 130997 | 2.70× |
| Phase 6-B 优化后（当前） | 121192 | 2.50× |

优化内容：把标签读提前到“接受请求”的当拍，并允许在交付上一个响应的同一拍接受
下一个请求，命中延迟由 4 拍降到 2 拍。

### 5.2 PMU 实测（VecAdd，minimal）

```text
PMU cycles=121234          PMU idle_cycles=46        PMU warp_occupancy=272381
PMU l1i_hit=283            PMU l1i_miss=50           PMU l1d_hit=195
PMU l1d_miss=3180          PMU l1_invalidation=11348 PMU l1_fill=3230
PMU l2_hit=3233            PMU l2_miss=3227          PMU l2_fill=3227
PMU l2_store=5674          PMU mem_read=6454         PMU mem_write=5674
PMU bypass=5674
```

这些数字彼此自洽，可以当交叉校验看：

* `l1_fill = l1d_miss + l1i_miss = 3180 + 50 = 3230`。
* `l1_invalidation = 2 × l2_store = 2 × 5674 = 11348`：minimal 只有 1 个核，
  但有 L1I 和 L1D 两个 L1，每次 store 两者各失效一次。
* `mem_read = 2 × l2_miss = 2 × 3227 = 6454`：每个 L2 miss 取 2 拍（64 字节行、
  32 字节 beat）。
* `mem_write = l2_store = bypass = 5674`：每个 store 在 L1D 记一次 bypass，
  在 L2 记一次 store，都是同一笔事务在不同层的计数。

### 5.3 L1D 命中率偏低的原因

`l1d_hit=195` 对 `l1d_miss=3180`，命中率约 5.8%。原因是设计策略本身：
**写直达 + 每次 store 全量失效 + 不写分配**，意味着“store 某行之后再 load 同一行”
必然 miss。kernel 的栈流量正好是这种模式（先写栈帧再读回），所以命中率很低。

这是本设计的已知弱点，不是 bug。改进方向是给 L1D 加写分配（把 store 合并进已缓存
的行，再由 L2 统一写回），但那会引入脏行与回写路径，属于下一轮工作。

### 5.4 t26_multicore 的 PMU（standard，2 核）

```text
PMU cycles=1114   PMU l1i_hit=9    PMU l1i_miss=6    PMU l1d_hit=4
PMU l1d_miss=8    PMU l1_invalidation=88   PMU l1_fill=14
PMU l2_hit=16     PMU l2_miss=12   PMU l2_store=22   PMU mem_write=22
```

`l1_invalidation = 4 × 22`：2 个核 × 2 个 L1 = 4 个 L1 缓存，每次 store 各失效一次。

---

## 6. Phase 6 验收对照

| spec §25 Phase 6 要求 | 状态 | 证据 |
|---|---|---|
| 多 Warp | 完成（Phase 3/4） | `t15_multiwarp`、`t19_wspawn`、`t20_wspawn_one` |
| Shared Memory | 完成（Phase 3/4） | `t14_smem`、`t17_smemops` |
| Barrier | 完成（Phase 3/4） | `t15_multiwarp` |
| Atomic | 完成（Phase 3/4） | `t13_atomics` |
| 多 Core | **本阶段完成** | `t26_multicore` 在 2 核配置下通过，core id 实测为 0/1 |
| L1/L2 Cache（spec §4） | **本阶段完成** | 3.2 / 3.3 / 3.4 |
| On-chip Interconnect（spec §4） | **本阶段完成** | `gpu_mem_arbiter` + L1 仲裁器 |
| Performance Monitoring Unit（spec §4） | **本阶段完成** | 5.2 / 5.4 |

---

## 7. 未完成与限制

### 7.1 本阶段未做

* **多核 VecAdd 差分。** 现有 VecAdd 以 `+GRID_X=1` 启动，只有一个 CTA。要做多核
  VecAdd 需要让两个 CTA 写不相交的结果区（现有 kernel 每个 CTA 都会写完整的
  `c`，且两个 CTA 会共用同一片栈，直接改成 2 个 CTA 会引入真实数据竞争）。
  这需要一个新的 kernel 或改造 host 侧，属于 Phase 7 的工作。
* **缓存的 miss 流水。** 见 5.1。
* **L1D 写分配 / L2 写回。** 见 5.3。

### 7.2 设计限制（已写入 `spec/microarchitecture.md` §9）

* 全局 AMO 在内存执行，不在 L2 内。
* 跨核一致性只对通过内存同步的程序成立；真正并发的读写可能看到任一值。
* LR/SC 保留是核内的。
* 缓存一次只处理一个请求。
* 缓存无法感知 host 对内存的改写，只能靠每次 launch 的全量冲刷。

### 7.3 继承自 Phase 4 的未确证项（未解决，不得声称已解决）

* `vx_pred` 的架构语义（当前实现为“谓词寄存器、无人消费”）。
* `vx_shfl_*` 无差分覆盖：参考模型 `gpgpu_ref.py` 在该处抛 not covered，
  `gpu_sfu.sv` 的 `bc_eff` 修复没有差分测试。
* `fu_round_pack` 的 `w==0 && stk_in` 防御分支未做可达性断言。
* split 时 `M==0` 未特殊处理。
* 记分牌在 warp 退役时清 pending 的残留冒险。
* `vx_wgather` / `vx_tex` 未实现；`CUSTOM1`(0x2B) 整体 illegal；`aq` / `rl` 被忽略。

### 7.4 仍未完成的 Phase 5

Phase 5 只完成了综合兼容性缺陷修复。以下仍挂起：

* 存储器宏映射（2R1W → 2×1R1W 复制 + 深度/宽度分解包装）。
* 完整综合产物（`synth.v` / `synth.json` / `synth.sdc` / `synthesis.log` /
  `cell_statistics.json` / `area_report.json`）。
* `scripts/synth_asic.sh`（spec §24）。
* `docs/phase5_synthesis.md`。

阻塞点（Phase 5 侦察结论，仍然有效）：Nangate45 只有 1RW FakeRAM，无法物理实现
4 读口寄存器堆；ASAP7 的 `fakeregfile_*` 是 1R1W 可用但 4 读口需 4 份复制；
FakeRAM 没有 GDS，ASAP7 附带的 Verilog 行为模型与 liberty 引脚不一致且写模型是 OR，
门级仿真缺可用宏模型。

### 7.5 本阶段新增的缓存对综合的影响（未评估）

缓存把大量 SRAM 阵列（minimal 下 L1D 16 KiB、L1I 4 KiB、L2 64 KiB）加进了设计，
tag 表项宽度为 `round_up(TAG_W+1, 8)`。本阶段只跑了 elaborate + `check -assert`，
**没有**跑完整综合，因此没有面积、时序或单元统计数字。Phase 5 的完整综合与
Phase 8 的物理实现需要重新评估这些阵列。

---

## 8. 复现命令

```bash
export VERILATOR=$HOME/tools/verilator-5.046/bin/verilator
export OBJCACHE=""

bash scripts/lint_rtl.sh minimal
bash scripts/lint_rtl.sh standard
bash scripts/lint_rtl.sh performance
bash tests/isa/run_tests.sh minimal
bash tests/isa/run_tests.sh standard
bash tests/bench/run_vecadd.sh minimal
bash scripts/check_synth_compat.sh minimal /tmp/gpgpu-synth-compat

# PMU 计数在完整仿真日志里
grep -E '^PMU ' build/vecadd/sim.log

# 两个 CTA 的 core id（比较窗口之外）
bash sim/verilator/run_sim.sh standard build/isa/t26_multicore.hex \
  +ENTRY=0x10000 +KARGS=0x20000 +BLOCK_X=32 +BLOCK_Y=1 +BLOCK_Z=1 \
  +GRID_X=2 +GRID_Y=1 +GRID_Z=1 \
  +DUMP_FILE=/tmp/t26_core.rtl +DUMP_ADDR=0x35000 +DUMP_BYTES=16
```
