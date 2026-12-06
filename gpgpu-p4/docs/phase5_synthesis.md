# Phase 5 报告：Yosys 综合与综合兼容性

Phase 5 的目标（spec §25）是「使用 Yosys 对最小 GPU 进行真实 ASIC 综合，提前解决
综合兼容性」。本报告只写实际运行过的检查；没做的事在第 5 节列出。

**本阶段实际达到的程度**：综合兼容性已解决，并建立了可重复的门禁；但 Phase 5 当时
只跑到「slang 阐述 + 网表检查」，**没有**做工艺映射，因此 Phase 5 没有产出任何面积、
时序或标准单元统计数字。工艺映射后的数字由 Phase 8 的 ORFS Nangate45 流程产生，
见 `docs/phase8_*.md`。

---

## 1. 修复的三个综合兼容性缺陷

Verilator lint 与 Yosys 的差异是本阶段的核心发现：lint 通过并不等于可综合。三个缺陷
都是 Verilator 接受、Yosys（slang 前端或 `check -assert`）拒绝的。

| # | 缺陷 | 症状 | 为什么 lint 不报 | 修法 | commit |
|---|---|---|---|---|---|
| 1 | `gpu_pkg` 中 `WCTA_BITS` 先用后声明 | slang 报 use before declaration | Verilator 接受先使用后声明的 localparam | 把 `localparam WCTA_BITS` 移到 `warp_cta_t` 定义之后 | `8b954d9` |
| 2 | `gpu_lsu` 符号扩展循环的下界依赖 `size_q` | 综合前端必须静态展开循环，循环次数不是常量 | 仿真语义完全正确，只是不可展开 | 改为 `for (b = 0; b < 8; b++) if (b >= size_q) ...` | `fc8bc6b` |
| 3 | `ctrl_q` / `out_ctrl` 的部分字段只在异步复位分支被赋值 | `check -assert` 报该位无驱动/多驱动 | Verilator 不做驱动分析 | 同步分支补齐所有字段；`gpu_fpu.err_unsupported` 由「只在复位清零的寄存器」改为 `assign 1'b0` | `e2d3e85` |

第 3 项的根因值得记一笔：只被异步复位写入的寄存器位，在 Yosys 优化后驱动被消掉，
`check -assert` 才会报出来。修法不是加 `dont_touch`，而是让每个字段在同步分支
也有确定的驱动。

同类问题在 Phase 6 又出现一次（`acc` 先用后声明），说明这条门禁必须常驻，不能只跑
一次。

---

## 2. 门禁：`scripts/check_synth_compat.sh`

```bash
scripts/check_synth_compat.sh [config] [outdir]
```

流程固定为：

1. `scripts/gen_config.py` 生成该配置的 `gpu_config_pkg.sv`；
2. 在 ORFS 容器内用 `plugin -i slang` + `read_slang -D SYNTHESIS --keep-hierarchy
   --compat=vcs --ignore-assertions --top gpu_top` 阐述全部 RTL；
3. `hierarchy -check` → `proc` → `opt_expr` → `opt_clean` → `check -assert`；
4. `stat` 结果写入 `cell_statistics.txt`。

它在工艺映射之前停下，所以分钟级就能跑完，用来当日常门禁；完整综合留给 Phase 8。
锁存器的判据是 `cell_statistics.txt` 里出现 `$dlatch` / `$adlatch` /
`$_DLATCH`（**不要**用 `grep PROC_DLATCH` 数日志，那会命中 pass 名称行）。

---

## 3. 实际运行结果

服务器 `/tmp/gpgpu-p7`，ORFS 镜像 `openroad/orfs:26Q3-52-gc90beac09`
（Yosys 0.64+post + yosys-slang）。三个配置都跑过，全部通过。

| 项 | minimal | standard | performance |
|---|---:|---:|---:|
| 退出码 | 0 | 0 | 0 |
| `ERROR` 行数 | 0 | 0 | 0 |
| `Warning` 行数 | 0 | 0 | 0 |
| 锁存器单元（`$dlatch` / `$adlatch` / `$_DLATCH`） | 0 | 0 | 0 |
| 单元总数（阐述后、映射前） | 64,514 | 164,409 | 470,290 |
| wires | 60,656 | 155,281 | 449,118 |
| wire bits | 2,522,946 | 6,345,969 | 2.07e7 |
| memories | 280 | 1,079 | 4,237 |
| memory bits | 1,529,796 | 4,461,480 | 1.14e7 |
| 耗时 | 118.82 s | 609.66 s | 1,690.37 s |
| 峰值内存 | 1,129 MB | 1,894 MB | 4,737 MB |

`performance` 的 wire bits 与 memory bits 超过 1e7，Yosys 用科学计数法输出，因此只能
给出两位有效数字。

单元数是 RTL 级单元（`$mux`、`$eq`、`$add`…），**不是**标准单元数，不能当作面积
估计。

### 3.1 存储位数的核算（`minimal`）

`memory bits = 1,529,796`，与 `minimal` 配置逐项对得上：

| 阵列 | 规格 | 位数 |
|---|---|---:|
| 寄存器堆 | 32 bank × 32 行 × 64 位 × 4 lane × 2 文件（int/fp） | 524,288 |
| Shared Memory | 4 bank × 1024 × 64 | 262,144 |
| L1D 数据 | 2 way × 128 × 512 | 131,072 |
| L1D tag | 2 way × 128 × 40 | 10,240 |
| L1I 数据 | 2 way × 32 × 512 | 32,768 |
| L1I tag | 2 way × 32 × 40 | 2,560 |
| L2 数据 | 4 way × 256 × 512 | 524,288 |
| L2 tag | 4 way × 256 × 40 | 40,960 |
| 合计 | | 1,528,320 |

差额 1,476 位来自 `gpu_fifo` / `gpu_thread_state` 等处的窄阵列。这一项核对的作用是
证明没有阵列被静默丢弃（spec §7「不得通过删除存储容量获得虚假的面积优势」）。

---

## 4. Phase 5 侦察结论：存储器宏是真正的阻塞点

Phase 5 当时给出的结论是：Nangate45 平台只有 1RW FakeRAM，没有多端口宏，也没有 GDS，
因此原设计的 2 副本 2R1W 寄存器堆无法映射。这个结论在 Phase 8 被解决，方案是：

* 寄存器堆按寄存器号分成 32 个 bank，每 bank 一个 1RW 宏；
* 同一 (warp, reg) 的读写不同拍，跨 warp 的同寄存器号冲突用**读侧 stall** 解决；
* 缓存的三级阵列本来就读写互斥，零 RTL 改动映射到单个 1RW 宏。

细节、宏清单与周期代价见 Phase 8 报告。本报告只记录：Phase 5 的阻塞点结论成立，
并且已在 Phase 8 消除，而不是被绕过。

---

## 5. 本阶段没有做的事

* **没有工艺映射**。因此没有标准单元数、没有面积、没有时序、没有 `synth.v` /
  `synth.json` / `synth.sdc`。这些产物由 Phase 8 的 ORFS 流程产生
  （`scripts/build_asic.sh --pdk nangate45`）。
* **`standard` / `performance` 只做到阐述级**。第 3 节的数字对三个配置都成立，
  但工艺映射与物理实现只针对 `minimal`（spec §26 第 10 项只要求最小配置）。
* **没有门级仿真**（Phase 12）。

---

## 6. 复现

```bash
# 在 EDA 服务器上（需要 ORFS 容器镜像）
bash scripts/check_synth_compat.sh minimal /tmp/gpgpu-synth-compat
bash scripts/check_synth_compat.sh standard /tmp/gpgpu-synth-compat-std
bash scripts/check_synth_compat.sh performance /tmp/gpgpu-synth-compat-perf

# 完整综合与物理实现（Phase 8）
bash scripts/build_asic.sh --pdk nangate45 --config minimal
```
