# Phase 7 报告：CUDA Benchmark 与差分验证

本阶段对应 `docs/project_spec.md` §25「Phase 7：完成 CUDA Benchmark 和差分验证」，
验收依据是 §10（CUDA Benchmark，至少 20 项真实 RTL CUDA 测试）与 §9（差分验证）。

本报告只写本次实际运行得到的结果。未运行的项目在第 8 节单独列出，不计入通过数。

---

## 1. 本阶段交付

### 1.1 Benchmark

新增 10 个 benchmark 目录（每个含真实 `.cu` 源码 + `bench.py` 启动描述 + CPU golden）：

* `benchmarks/level2/warp_shuffle/`
* `benchmarks/level3/{naive_gemm,tiled_gemm,softmax,layernorm,conv2d,stencil,bfs,spmv,attention}/`

连同 Phase 7 早期提交加入的 Level 1 全 7 项与 Level 2 九项，自编 benchmark 共 **26 个**。

本阶段后半段新增 **Level 4 公开 Benchmark 15 个**（`benchmarks/level4/`），来自
Rodinia 3.1、PolyBench/GPU 1.0、Hetero-Mark 与 NVIDIA CUDA Samples 四个公开套件。
来源、许可证、上游 commit 与逐文件字节比对结果见 `benchmarks/level4/SOURCES.md`。
`benchmarks/` 下合计 **41 个** benchmark。

### 1.2 验证基础设施

| 文件 | 作用 |
|---|---|
| `tools/host/gpgpu_host.py` | 通用 host 驱动：`prepare` 生成镜像/launch.args/ref.args，`check` 做三重比对。Level 4 阶段新增 `kernel_idx` / `lookup_num_args()` / `static_lmem_bytes(kernel_idx)`，支持一个翻译单元里的多个 kernel 分别 launch（`e207304`） |
| `tests/bench/run_bench.sh` | 一条命令跑完「CuPBoP 编译 → RTL 仿真 → 参考模型 → 比对」。Level 4 阶段新增从 `bench.py` 的 `CC_FLAGS` 读取额外编译参数并传给 `gpgpu-cc`（`e207304`） |
| `scripts/gpgpu-cc` | 补上漏掉的 `VORTEX_SCHEDULE_FLAG` / `VORTEX_LOCALMEM_FLAG`（`5a98908`）；Level 4 阶段新增 `-D` / `-I` / `--extra` 透传与 `-I$SRC_DIR`，并修掉 `-D*` / `-I*` 被 `case` 的 `*)` 分支吞掉的缺陷（`e207304`、`4ccdbf9`） |
| `sim/verilator/tb/gpu_tb.sv` | 新增 `+TRACE_BAR`（`4fd521c`）与 `+TRACE_WARP`（`bb810ff`）探针 |

### 1.3 RTL 修改

`rtl/control/gpu_barrier.sv`、`rtl/core/gpu_core.sv`（详见第 5 节）。

Level 4 阶段**没有改任何 RTL 源文件**。唯一涉及硬件的改动是配置参数
`DIVERGENCE_STACK_DEPTH`：`configs/minimal.json` 与 `configs/standard.json` 从 8 提到 16
（`configs/performance.json` 本来就是 16）。RTL 侧本来就正确地按配置判断栈满
（`gpu_thread_state.sv` 的 `cur_sp == DIV_W'(DIV_DEPTH)`），改的只是容量。

### 1.4 参考模型修改

`tools/refmodel/gpgpu_ref.py`：屏障按 (id, 硬件 CTA) 建槽并「一起释放」、
`vx_wspawn` 不清目标 warp 寄存器、`--entry-warps` 与 `CSR_CORE_ID`、
`vx_shfl_up/down/bfly/idx`。

Level 4 阶段把 divergence stack 深度从硬编码的 `8` 改成从配置读
`DIVERGENCE_STACK_DEPTH`，并在结果行里报告实测峰值 `max_div_depth=<峰值>/<上限>`
（`aea1391`）。

---

## 2. 差分验证方法

每个 benchmark 做**三重比对**：

1. **RTL**（Verilator 仿真真实 RTL，非行为级模型，无 CPU 回退）
2. **CPU golden**（`bench.py` 里用 Python 算出的权威期望值）
3. **Independent Functional Simulator**（`tools/refmodel/gpgpu_ref.py`）

三者两两一致才判通过。spec §9 明确警告「RTL 与参考模型可能一致地错」，本阶段
`stencil` 正好撞上这个盲区：RTL 与参考模型都得到 64/64 一致，但与 CPU golden 有
56/64 不符 —— 根因是内核自己把 halo 行距（10）当成内部宽度（8）去除了。两边「一致地
错」只有 CPU golden 能抓出来，所以第 3 条比对不是冗余的。

比对窗口只覆盖 `bench.py` 里 `outputs` 声明的缓冲；输出区在启动前预填哨兵
`0xDEADBEEF`（含对齐填充），因此「内核漏写」不会被读回的 0 掩盖。

---

## 3. Benchmark 清单与规模

spec §10 要求「记录所有输入规模、Block Size 和源代码修改」。自编的 Level 1/2/3 共 26 项
如下（`grid`/`block` 为 `bench.py` 中的实际启动参数）；Level 4 的 15 项见 3.2。

| Level | Benchmark | grid | block | 输入 | 输出 | 配置 |
|---|---|---|---|---|---|---|
| 1 | vecadd | 32×1×1 | 32×1×1 | a,b 各 4096 B | c 4096 B | minimal |
| 1 | saxpy | 8×1×1 | 32×1×1 | x 1024 B | y 1024 B | minimal |
| 1 | int_arith | 8×1×1 | 32×1×1 | a,b 各 1024 B | c 1024 B | minimal |
| 1 | fp32_arith | 8×1×1 | 32×1×1 | a,b,c 各 1024 B | out 1024 B | minimal |
| 1 | memcopy | 16×1×1 | 32×1×1 | src 512 B | dst 512 B | minimal |
| 1 | thread_indexing | 4×4×1 | 8×8×1 | — | coord,blockcoord 各 4096 B | minimal |
| 1 | branch_divergence | 8×1×1 | 32×1×1 | a 1024 B | out 1024 B | minimal |
| 2 | shared_memory | 4×1×1 | 64×1×1 | in 1024 B | out 1024 B | minimal |
| 2 | reduction | 4×1×1 | 64×1×1 | in 1024 B | out 16 B | minimal |
| 2 | prefix_sum | 4×1×1 | 64×1×1 | in 1024 B | out 1024 B | minimal |
| 2 | transpose | 4×4×1 | 8×8×1 | in 4096 B | out 4096 B | minimal |
| 2 | histogram | 4×1×1 | 64×1×1 | in 1024 B | bins 32 B | minimal |
| 2 | atomic_add | 4×1×1 | 64×1×1 | in 1024 B | acc 4 B | minimal |
| 2 | atomic_cas | 2×1×1 | 32×1×1 | in 256 B | counter 4 B | minimal |
| 2 | warp_shuffle | 4×1×1 | 64×1×1 | in 1024 B | out 1024 B | minimal |
| 2 | multi_block | 8×1×1 | 64×1×1 | in 2048 B | out 2048 B | minimal |
| 2 | multi_core | 8×1×1 | 64×1×1 | in 2048 B | out 2048 B | **standard** |
| 3 | naive_gemm | 4×1×1 | 64×1×1 | a,b 各 1024 B | c 1024 B | minimal |
| 3 | tiled_gemm | 2×2×1 | 8×8×1 | a,b 各 1024 B | c 1024 B | minimal |
| 3 | softmax | 4×1×1 | 64×1×1 | in 1024 B | out 1024 B | minimal |
| 3 | layernorm | 4×1×1 | 64×1×1 | in 1024 B | out 1024 B | minimal |
| 3 | conv2d | 1×1×1 | 64×1×1 | in 256 B, kw 36 B | out 144 B | minimal |
| 3 | stencil | 1×1×1 | 64×1×1 | a,b 各 400 B | out 256 B | minimal |
| 3 | bfs | 1×1×1 | 64×1×1 | nbr 1024 B, dist/tmp 各 256 B | out 256 B | minimal |
| 3 | spmv | 1×1×1 | 64×1×1 | rowPtr 260 B, colIdx/val 各 1024 B, x 256 B | y 256 B | minimal |
| 3 | attention | 1×1×1 | 64×1×1 | q,k,v 各 128 B | out 128 B | minimal |

### 3.1 源码来源与修改记录

**来源**：Level 1/2/3 的 26 个 `.cu` 都是本项目为验证而原创编写的真实 CUDA 源码，
没有从任何公开套件复制，因此不涉及第三方 benchmark 的许可证与修改记录。

Level 4 的 15 项**不是**自编，而是四个公开套件的 upstream kernel；其来源、许可证与
修改记录单独写在 3.2 与 `benchmarks/level4/SOURCES.md`。

**为通过工具链而做的修改（如实记录）**：

* `stencil`：内核签名从 `stencil(int*,int*,int*,int w)` 改为
  `stencil(int*,int*,int*,int w,int hw)`，`args` 增加 `HW`。原因是原版把 halo
  行距当成内部宽度去除，结果本身是错的（`5279ade`）。
* **Level 3 九项全部使用整数 / 定点算术**，不使用浮点 `expf` / `sqrtf`：
  * `softmax`：base-2 整数指数 `e = 1 << (max - x)`，输出 `(e*1024)/sum`（Q10）。
  * `layernorm`：整数均值/方差 + 16 次固定迭代的整数开方，输出 `dev*16/isqrt(var)`；
    `bench.py` 用 `cdiv()` 模拟 C 的向零截断除法。
  * `attention`：S=8、D=4，score = `Σ Q*K / 2`，base-2 softmax（Q10），
    输出 `Σ p*V / 1024`。
  * 理由：RTL 的 `gpu_sfu.sv` 只有 vote / shuffle / wgather，**没有 exp / sqrt 单元**，
    且 FPU 除法舍入的正确性尚未确证。整数化使 CPU golden 精确、且与求值顺序无关，
    代价是这些 benchmark 不测浮点超越函数。
* `warp_shuffle`：使用两个 `__shfl_xor_sync`（掩码 16 与 8），避开
  `__shfl_down_sync` 在 lane 31 源 lane 越界时的语义歧义。

**未修改语义**：所有 benchmark 都由 CuPBoP 以 schedule 2（1:1 线程映射）编译，
没有把 CUDA 程序手工改写成专用硬件。`atomic_cas` 的 `atomicCAS` 被 CuPBoP 降级为
LR/SC 循环，这是工具链行为，不是本项目的改写。

---

### 3.2 Level 4 公开 Benchmark：来源、许可证与修改记录

完整记录（含 26 个 vendored 文件的逐文件 SHA-256 比对表）见
`benchmarks/level4/SOURCES.md`；许可证全文同时放在各 benchmark 目录的 `LICENSE`
与 `licenses/level4/`。

| 套件 | 上游仓库 | 分支 @ commit | 许可证 |
|---|---|---|---|
| Rodinia 3.1 (CUDA) | `github.com/yuhc/gpu-rodinia` | `master` @ `9c10d3e` | University of Virginia BSD 式 |
| PolyBench/GPU 1.0 | `github.com/cavazos-lab/PolyBench-ACC`（`CUDA/`） | `master` @ `70ea4ca` | BSD-3-Clause（Univ. of Delaware）+ PolyBench（OSU） |
| Hetero-Mark | `github.com/NUCAR-DEV/Hetero-Mark` | `Develop` @ `aa685e0` | MIT 式（Northeastern Univ. NUCAR） |
| NVIDIA CUDA Samples | `github.com/NVIDIA/cuda-samples` | `master` @ `0ec046d` | BSD-3-Clause（NVIDIA），并指向 CUDA EULA |

**PolyBench/GPU 1.0 官方 tarball 已下线**（`cse.ohio-state.edu`、
`web.cse.ohio-state.edu`、`cs.colostate.edu` 三个下载地址都返回 HTML 错误页，
`archive.org/wayback/available` 返回 429）。本项目改用同一作者团队维护的
PolyBench-ACC 的 `CUDA/` 目录，其文件头自述
`gemm.cu: This file is part of the PolyBench/GPU 1.0 test suite.`。
这是替代来源，如实记录，不冒充官方 tarball。

**逐字节比对结论**：把 26 个 vendored 源文件重新从上述 pinned commit 下载并按 SHA-256
比对，**20 个与上游完全一致**，6 个有差异，差异全部如下：

| 文件 | 差异 |
|---|---|
| `rodinia_pathfinder/rodinia_pathfinder.cu` | `#define BLOCK_SIZE 256` → `128`（minimal 配置一个 block 最多 128 线程）；另加前置 provenance 注释。device kernel `dynproc_kernel()` 逐字节未动 |
| `polybench_gesummv/gesummv.cuh` | `MINI_DATASET` 分支里 `#define N 1024` → `64` |
| `polybench_mvt_k1/mvt.cuh`、`polybench_mvt_k2/mvt.cuh` | 同上 |
| `heteromark_fir/heteromark_fir.cu` | `__global__` kernel `FIR` 逐字保留；上游的 `FIRCudaBenchmark` host 类（需要整棵 Hetero-Mark 头文件树，且从不在 RTL 上运行）被省略，换成 `int main(){return 0;}`；加 `<stdint.h>` 与前置说明注释 |
| `heteromark_hist/heteromark_hist.cu` | 同上（kernel `Histogram` 逐字保留） |

**为什么不能用 `-DN=64`**：`cuda.h` 里有形参名叫 `N` 的函数声明，命令行的 `-DN` 在
include 之前生效会让 CUDA 头文件编译失败（`expected ')'`）。PolyBench 的 `.cuh`
本来就允许「用户自己定义尺寸」，所以数据集改用 `-DMINI_DATASET` + 改 vendored
`.cuh` 的 MINI 值来选，`.cu` 保持逐字节上游。

**Level 4 的输入数据为什么是整数值浮点**：PolyBench / CUDA Samples / Hetero-Mark
的输入全部取 1..mod 的整数值浮点，Rodinia `nn` 用毕达哥拉斯三元组。这样所有乘加在
binary32 下精确，**CPU golden 不依赖编译器是否把 `fmul+fadd` 融合成 `fmadd.s`**
（LLVM 的 CUDA 前端默认 `contract`，实测 PolyBench 的 IR 里有 59 处 `fmadd`）。
kernel 本身仍在 RTL 上跑完整的浮点控制流。`polybench_conv2d`（9 个系数 0.2/0.3/…
不是精确 binary32）与 `rodinia_hotspot`（含 `2.0` 字面量被 C 提升为 double）显式加
`--extra -ffp-contract=off`，让 golden 每步只舍入一次。

**规模参数**（全部在 `minimal` 配置上运行）：

| Benchmark | grid | block | 数据集 | 额外编译参数 |
|---|---|---|---|---|
| rodinia_pathfinder | 1×1×1 | 128×1×1 | cols=127, rows=2, iteration=1, border=1 | — |
| rodinia_hotspot | 1×1×1 | 8×8×1 | grid_rows=grid_cols=6, pyramid_height=1 | `-DRD_WG_SIZE_0_0=8`, `-ffp-contract=off` |
| rodinia_nn | 1×1×1 | 64×1×1 | numRecords=64, lat=0, lng=0 | `-ffp-contract=off` |
| polybench_gemm | 2×4×1 | 16×8×1 | NI=NJ=NK=32 | `-DNI=32 -DNJ=32 -DNK=32` |
| polybench_gesummv | 1×1×1 | 64×1×1 | N=64 | `-DMINI_DATASET` |
| polybench_syrk | 1×4×1 | 16×8×1 | NI=32, NJ=16 | `-DNI=32 -DNJ=16` |
| polybench_conv2d | 2×4×1 | 16×8×1 | NI=NJ=32 | `-DNI=32 -DNJ=32`, `-ffp-contract=off` |
| polybench_bicg_k1 | 1×1×1 | 64×1×1 | NX=NY=64, `kernel_idx`=0 | `-DNX=64 -DNY=64` |
| polybench_bicg_k2 | 1×1×1 | 64×1×1 | NX=NY=64, `kernel_idx`=1 | `-DNX=64 -DNY=64` |
| polybench_mvt_k1 | 1×1×1 | 64×1×1 | N=64, `kernel_idx`=0 | `-DMINI_DATASET` |
| polybench_mvt_k2 | 1×1×1 | 64×1×1 | N=64, `kernel_idx`=1 | `-DMINI_DATASET` |
| cudasamples_vectoradd | 4×1×1 | 64×1×1 | N=256 | — |
| cudasamples_matrixmul | 2×2×1 | 8×8×1 | HA=16, WA=WB=16, kernel `matrixMul_bs8_64bit` | — |
| heteromark_fir | 1×1×1 | 64×1×1 | num_taps=8, num_data=63 | — |
| heteromark_hist | 1×1×1 | 64×1×1 | num_colors=8, num_pixels=64 | — |

所有 PolyBench benchmark 另加 `-DPOLYBENCH_USE_SCALAR_LB` 与
`-I benchmarks/level4/polybench_common`。

**这些不是性能结果**：数据集规模是为了塞进 minimal 配置的 16 KiB shared memory 与
128 线程 block 上限而选的，不得当作性能数字引用。

---

## 4. 验证结果

全部在 EDA 服务器上实际运行。Level 1/2/3 与门禁的原始结果对应 `edd4d20`；
Level 4 与本阶段的工具链 / 配置改动对应 `1a26461`，并在其上重跑了 Level 1/2/3 全量
回归（周期数与改动前逐一相同，见第 6 节）。

### 4.1 门禁

全部在 HEAD `1a26461` 上重跑（因为 `minimal` 与 `standard` 的
`DIVERGENCE_STACK_DEPTH` 改成了 16，两个配置的门禁都必须重新确认）：

| 检查 | 配置 | 结果 |
|---|---|---|
| `scripts/lint_rtl.sh` | minimal | 0 |
| `scripts/check_synth_compat.sh` | minimal | 0（`elaborate.log` 里 `^ERROR` 计数为 0） |
| `tests/isa/run_tests.sh` | minimal | `passed=26 failed=0` |
| `scripts/lint_rtl.sh` | standard | 0 |
| `scripts/check_synth_compat.sh` | standard | 0（`^ERROR` 计数为 0） |
| `tests/isa/run_tests.sh` | standard | `passed=26 failed=0` |
| `scripts/lint_rtl.sh` | performance | 0 |

`scripts/lint_rtl.sh` 不传 `-Wall`，抓不到 UNDRIVEN / 多驱动；只有
`check_synth_compat.sh`（Yosys `check -assert`）能抓，所以两个都跑。

`check_synth_compat.sh` 走 slang 前端 + `proc` / `opt_expr` / `opt_clean` /
`check -assert` / `stat`，停在工艺映射之前。`PROC_DLATCH` 一趟没有报任何锁存器
（spec 要求 RTL 不得有锁存器），这是深度改动后重新确认的。

### 4.2 Level 1（7/7 三重比对全绿）

| Benchmark | cycles | minstret | 比对字数 |
|---|---:|---:|---:|
| vecadd | 189740 | 2434 | 1024 |
| saxpy | 124116 | 1498 | 256 |
| int_arith | 125404 | 1634 | 256 |
| fp32_arith | 125317 | 1538 | 256 |
| memcopy | 146427 | 1762 | 128 |
| thread_indexing | 192638 | 2788 | 2048 |
| branch_divergence | 125012 | 1650 | 256 |

### 4.3 Level 2（9/10 三重比对全绿）

| Benchmark | cycles | minstret | cta_done | 比对字数 | 状态 |
|---|---:|---:|---:|---:|---|
| shared_memory | 167661 | 1853 | 1 | 256 | PASS |
| reduction | 248687 | 4625 | 1 | 16 | PASS |
| prefix_sum | 282334 | 5121 | 1 | 256 | PASS |
| transpose | 414116 | 4581 | 1 | 1024 | PASS |
| histogram | 124217 | 1524 | 1 | 16 | PASS |
| atomic_add | 123887 | 1468 | 1 | 16 | PASS |
| warp_shuffle | 122735 | 1532 | 1 | 256 | PASS |
| multi_block | 566106 | 7120 | 4 | 512 | PASS |
| multi_core（standard，2 核） | 282165 | 5030 | 2 | 512 | PASS |
| atomic_cas | — | — | — | — | **FAIL（工具链限制，见 4.6）** |

### 4.4 Level 3（9/9 三重比对全绿）

| Benchmark | cycles | minstret | 比对字数 |
|---|---:|---:|---:|
| naive_gemm | 139071 | 2844 | 256 |
| tiled_gemm | 324643 | 4157 | 256 |
| softmax | 322893 | 7431 | 256 |
| layernorm | 342955 | 8149 | 256 |
| conv2d | 85302 | 1268 | 48 |
| stencil | 101587 | 1248 | 64 |
| bfs | 131444 | 2266 | 64 |
| spmv | 82631 | 1216 | 64 |
| attention | 104022 | 1439 | 32 |

### 4.5 Level 4 公开 Benchmark（15/15 三重比对全绿）

全部在 `minimal` 配置上实际运行。`max_div_depth` 是参考模型实测的 divergence stack
峰值深度（上限 16）。

| Benchmark | 套件 | cycles | minstret | 比对字数 | max_div_depth |
|---|---|---:|---:|---:|---:|
| rodinia_pathfinder | Rodinia 3.1 | 206951 | 2425 | 128 | 7/16 |
| rodinia_hotspot | Rodinia 3.1 | 188681 | 1913 | 48 | 7/16 |
| rodinia_nn | Rodinia 3.1 | 84870 | 1132 | 64 | 7/16 |
| polybench_gemm | PolyBench/GPU 1.0 | 333769 | 6949 | 1024 | 7/16 |
| polybench_gesummv | PolyBench/GPU 1.0 | 175993 | 2406 | 128 | 7/16 |
| polybench_syrk | PolyBench/GPU 1.0 | 324661 | 5093 | 1024 | 7/16 |
| polybench_conv2d | PolyBench/GPU 1.0 | 289347 | 5221 | 1024 | 7/16 |
| polybench_bicg_k1 | PolyBench/GPU 1.0 | 98023 | 1998 | 64 | 7/16 |
| polybench_bicg_k2 | PolyBench/GPU 1.0 | 125918 | 2000 | 64 | 7/16 |
| polybench_mvt_k1 | PolyBench/GPU 1.0 | 119551 | 2000 | 64 | 7/16 |
| polybench_mvt_k2 | PolyBench/GPU 1.0 | 101306 | 1998 | 64 | 7/16 |
| cudasamples_vectoradd | CUDA Samples | 122997 | 1508 | 256 | 7/16 |
| cudasamples_matrixmul | CUDA Samples | 342351 | 4124 | 256 | 7/16 |
| heteromark_fir | Hetero-Mark | 84709 | 1412 | 64 | 7/16 |
| heteromark_hist | Hetero-Mark | 126844 | 1650 | 16 | **9/16** |

几点说明：

* `heteromark_hist` 是唯一把 divergence stack 用到 9 层的 benchmark（见第 5 节第 14 项），
  其余全部停在 7 层。它也是唯一真正执行 `atomicAdd`（IR 里是 `atomicrmw add`，
  降级为 `amoadd.w`）的 Level 4 benchmark。
* `rodinia_hotspot` 的比对字数是 48 而不是 36：host 驱动把每个输出缓冲补齐到 64 字节
  边界，补齐的 12 个字**也在比对范围内**，必须仍是哨兵 `0xDEADBEEF`，所以这不是
  空过。`heteromark_hist` 的 16 字同理（8 个计数 + 8 个填充字）。
* `cudasamples_matrixmul` 的 `kernel_idx=0` 已核对：`lookup.txt` 里
  `0 trixMul_bs8_64bit 5`（mangled 名前缀被 translator 截断），即 8×8=64 线程的实例，
  是三个实例里唯一不超过 minimal 的 128 线程上限的。
* `cudasamples_vectoradd` / `cudasamples_matrixmul` 的 vendored `.cu` **没有 `main()`**
  （上游 driver-API 的 kernel 文件本就只有 device kernel）。`gpgpu-cc` 的 host 步骤与
  CuPBoP 的 `HostTranslation` 都能处理这种翻译单元，实测通过。

### 4.6 合计与未通过项

**三重比对全绿：40 项**（Level 1 七项 + Level 2 九项 + Level 3 九项 + Level 4 十五项），
满足 spec §10「至少完成 20 项真实 RTL CUDA 测试」。其中 15 项是公开套件的 upstream kernel。

**未通过：`atomic_cas`（1 项）。** 这是工具链限制，不是 RTL 缺陷，也不能算作通过：

* 内核是一个真正的 CAS 重试循环：`do { assumed = old; old = atomicCAS(...); } while (assumed != old);`
  不同线程在不同迭代退出，属于发散控制流。
* CuPBoP 把 `atomicCAS` 降级为 LR/SC 循环，但**没有**为重试分支生成 `vx_split` / `vx_join`。
* RTL 因此明确报 `err_code=3`（`ERR_DIVERGENT`）并停机，而不是活锁或给出错误结果 ——
  这符合 spec「不支持的特性必须给出明确错误」的要求。实测（`1a26461`，minimal；
  与 `edd4d20` 时的数值逐一相同）：

  ```text
  TB_RESULT cycles=68617 busy=1 halted=1 err_code=3 err_pc=0000000180000238 \
             err_instr=00000000 cta_done=0 minstret=1010 mem_errors=0 sparse_pages=33
  TB_FAIL halted: err_code=3 pc=0x180000238 instr=00000000
  ```

* 参考模型独立地报同一类问题：

  ```text
  REFMODEL-ERROR: divergent control flow at pc=0x180000244 (instr=0xfe089ae3);
  the program must use vx_split/vx_join
  ```

  注意两边报的是**不同的 PC**（RTL `0x180000238`、参考模型 `0x180000244`），因为 RTL 在
  指令发射时判定发散、参考模型在执行到该分支时判定。这不影响结论：两者都拒绝执行，
  都没有给出错误结果。

  把 `DIVERGENCE_STACK_DEPTH` 从 8 提到 16 **没有改变这一项的行为**：全量回归里
  它仍然在同样的周期（68617）、同样的 `err_pc=0x180000238`、同样的 `minstret=1010`
  停机，参考模型仍报同样的 PC 与同样的消息。这一项与 divergence stack 容量无关。

要通过这一项，需要改 CuPBoP 的 `atomicCAS` 降级路径（为重试循环插入 split/join），
或改用不依赖 CAS 重试循环的等价内核。前者超出本项目「复用软件生态」的边界，
后者会让 benchmark 不再测 CAS。两种做法都没有采用，如实记录为未通过。

---

## 5. 本阶段修掉的真实缺陷

| # | 缺陷 | 发现方式 | 后果 |
|---|---|---|---|
| 1 | `scripts/gpgpu-cc` 漏掉 `VORTEX_SCHEDULE_FLAG` / `VORTEX_LOCALMEM_FLAG` | 编译日志缺 schedule 行 | schedule 0 把 kernel 串行化，绕过硬件并行，benchmark 无法反映真实 SIMT 执行 |
| 2 | 参考模型 `vx_wspawn` 清空目标 warp 寄存器 | `shared_memory` 参考模型丢 `tp` | 参考模型与 RTL 状态漂移 |
| 3 | 屏障槽只取 barrier id 低位、且不区分 CTA | `prefix_sum` 挂死 | 不同 CTA 的同 id 屏障互相污染 |
| 4 | AMO 不是逐 lane 原子 | 差分比对 | 同一 warp 多 lane 的 AMO 只有最后一个生效 |
| 5 | host 输出区未预填哨兵 | 差分比对 | 内核漏写的位置读回 0，被掩盖 |
| 6 | 参考模型屏障「逐个释放」，RTL「一起释放」 | 差分比对 | 参考模型与 RTL 状态漂移 |
| 7 | LR/SC 预约是 warp 级而非 lane 级 | `atomic_add` 差分 | 多 lane 的 SC 判定错误 |
| 8 | `gpu_barrier.sv` 的 `rel_mask_q` 在同一 `always_ff` 有三处非阻塞赋值 | `+TRACE_BAR` 计数为 2× | 后两句覆盖前一句，刚释放的 warp 位复活，同一轮释放两次 |
| 9 | 屏障到达未按 `cq_out_valid` 门控 | `+TRACE_BAR`：BARREQ 每周期重复 | 控制队列弹出后总线保留旧记录，停在屏障上的 warp 每周期重复提交同一到达，partner 完成一个没人等待的幻影轮次 → `prefix_sum` 死锁 |
| 10 | **合成写回寄存器无反压** | `+TRACE_WARP`：`cand=0 haz=1 pndi=00000400` | `CTRL_SPLIT` / `CTRL_BAR_ARRIVE` 共用一组 `syn_wb_q`/`syn_mask_q`/`syn_data_q`。前一条的 8 个 slice 还没走完，后一条就覆盖它并把 `syn_slice_q` 归零，前一条的 `rd` 记分牌位**永远收不到 `sb_clr`**。warp 于是永久阻塞在 `vx_join <token>` → `shared_memory` / `transpose` 挂死 |
| 11 | `stencil` 内核把 halo 行距当内部宽度 | CPU golden 抓出（RTL 与参考模型「一致地错」） | 56/64 结果错误 |
| 12 | `scripts/gpgpu-cc` 的 `-D` / `-I` 分支只匹配字面 `-D` / `-I` | PolyBench 与 golden 全不一致，而 RTL 与参考模型一致 | `case "$1" in -D)` 匹配不到 `-DNX=64`，参数落到 `*)` 被当成源文件名吞掉；数据集退化成 STANDARD_DATASET（IR 里 `shl i64 %indvars.iv, 14` = 4096 floats）。因为最后一个真正的 `.cu` 会覆盖 `SRC`，编译不报错，所以是静默错误（`4ccdbf9`） |
| 13 | 参考模型把 divergence stack 深度硬编码为 8 | Hetero-Mark `hist` 参考模型报 `divergence stack overflow` | RTL 用配置里的 `DIVERGENCE_STACK_DEPTH`（`gpu_thread_state.sv` 的 `cur_sp == DIV_W'(DIV_DEPTH)`），参考模型却写死 `len(warp.stack) >= 8`。在 `performance`（深度 16）下参考模型会误报溢出（`aea1391`） |
| 14 | `minimal` / `standard` 的 `DIVERGENCE_STACK_DEPTH=8` 对真实库代码不够 | Hetero-Mark `hist`：RTL `err_code=4`（`ERR_DIVSTACK`）停机，参考模型 `divergence stack overflow` | LLVM 的循环 idiom 识别把 kernel 里的 `for (i<num_colors) priv_hist[i]=0` 变成一次 `memset` 调用；运行时 `memset` 的 `vx_split` 嵌套深 7，加上 kernel 自身的 2 层，峰值 9 > 8。实测把深度调到 64 后参考模型报 `max_div_depth=9/64`。深度改为 16（`aea1391`） |

### 5.1 第 10 项的定位过程

这一项值得单独记一笔，因为它的现象与第 9 项（屏障死锁）几乎一样：都是 warp 停在
`vx_join` 之前、`minstret` 不再增长。但屏障逻辑实测是正确的（8 次 BARREQ、
8 次 BARREL，两轮两 group 掩码正常排空）。定位靠的是新增的 `+TRACE_WARP` 探针，
它在最终死锁态给出：

```text
WDBG w=0 act=1 wait=0 cpend=0 | ibv=1 cnt=2 pend=0 drop=0 fpc=...2d8 ib0pc=...2d0 ib0=0005300b
     | candv=1 cand=0 haz=1 ocr=1 ociss=0 oc=000 | pndi=00000400 pndf=00000000
     | cqv=0 cqk=2 cqw=2 cqm=00000000 cqn=0 cqr=1 stall=0 lsu_idle=1
```

逐项排除：取指正常（`ibv=1`、`ib0` 正是 `vx_join a0`）、没有待处理控制记录
（`cpend=0`）、操作数收集器空闲（`ocr=1`）、LSU 空闲（`lsu_idle=1`，所以
`cq_retire_stall` 只是瞬态）。唯一为真的是 `haz=1` 且 `pndi=00000400` ——
bit 10 就是 **x10 = a0**，即 `vx_split_n a0, s4` 写入的令牌寄存器。

修法是给控制队列加反压（`6c8e2a5`）：

```systemverilog
assign cq_retire_stall = ((cq_out.kind == CTRL_TMC) && (cq_out.mask == '0) && !lsu_idle)
                      || (syn_valid_q && ((cq_out.kind == CTRL_SPLIT) ||
                                          (cq_out.kind == CTRL_BAR_ARRIVE)));
```

只在合成写回仍在进行、且队首确实会覆盖它时才停队列。写回仲裁
（`gpu_writeback.sv`）是 round-robin，合成源不会被饿死，所以这不是把死锁换成活锁；
`syn_wb.last` 也确实在最后一个 slice 置位，`sb_clr_valid` 能正常触发。

---

## 6. 性能代价

第 10 项的反压最多让控制队列停 8 拍（SLICES = 8），且只在队首是 split / barrier
arrive 时生效。实测**对已有 benchmark 零代价** —— 下列周期数与修复前逐一相同：

| Benchmark | 修复前 cycles | 修复后 cycles |
|---|---:|---:|
| vecadd | 189740 | 189740 |
| saxpy | 124116 | 124116 |
| int_arith | 125404 | 125404 |
| fp32_arith | 125317 | 125317 |
| memcopy | 146427 | 146427 |
| thread_indexing | 192638 | 192638 |
| branch_divergence | 125012 | 125012 |
| prefix_sum | 282334 | 282334 |
| multi_block | 566106 | 566106 |
| reduction | 248687 | 248687 |
| histogram | 124217 | 124217 |
| atomic_add | 123887 | 123887 |
| naive_gemm | 139071 | 139071 |
| tiled_gemm | 324643 | 324643 |
| softmax | 322893 | 322893 |
| layernorm | 342955 | 342955 |
| conv2d | 85302 | 85302 |
| stencil | 101587 | 101587 |
| bfs | 131444 | 131444 |
| spmv | 82631 | 82631 |
| attention | 104022 | 104022 |

`warp_shuffle` 的 RTL 周期数在补参考模型前后同为 122735（参考模型改动不涉及 RTL）。
`shared_memory`（167661）与 `transpose`（414116）此前挂死，无修复前基线可比。

### 6.1 divergence stack 深度 8 → 16 的代价

第 14 项把 `minimal` 与 `standard` 的 `DIVERGENCE_STACK_DEPTH` 从 8 提到 16
（`performance` 本来就是 16）。这只增加容量，不改变语义：

* 每条栈项是 `{mask[32], path_a[32], pc[64], phase[1]}` = 129 bit。minimal 下
  `NUM_WARPS=4`，所以触发器从 4×8×129 = 4128 bit 增加到 4×16×129 = 8256 bit。
* **对已有 benchmark 零周期代价**：全量回归里 Level 1/2/3 全部 25 项的 cycles 与
  深度为 8 时逐一相同（见第 4 节各表），参考模型实测这些 benchmark 的峰值深度都是
  `max_div_depth=7/16`，本来就在旧上限之内。Level 4 里 12 项在深度 8 下跑过、
  深度改成 16 后重跑，cycles 也逐一相同（pathfinder 206951、gemm 333769、
  syrk 324661、conv2d 289347、gesummv 175993、bicg_k1 98023、bicg_k2 125918、
  mvt_k1 119551、mvt_k2 101306、vectoradd 122997、matrixmul 342351、fir 84709）。
  只有 `heteromark_hist` / `rodinia_hotspot` / `rodinia_nn` 是深度 16 下首次跑通，
  没有深度 8 的基线可比（hist 在深度 8 下直接 `ERR_DIVSTACK` 停机）。

深度 16 的取值依据是实测的 9（Hetero-Mark `hist`），留了约 1.8 倍余量；这个数字
不是从任何第三方设计抄来的，而是本项目自己测出来的。

---

## 7. Phase 7 验收对照

| spec §25 Phase 7 要求 | 状态 | 证据 |
|---|---|---|
| §10 Level 1 基础测试（7 项） | 完成 | 4.2，7/7 三重比对全绿 |
| §10 Level 2 GPU 功能测试（10 项） | 9 项完成，1 项未通过 | 4.3；`atomic_cas` 见 4.6 |
| §10 Level 3 实际计算负载（9 项） | 完成 | 4.4，9/9 三重比对全绿 |
| §10 Level 4 公开 Benchmark | 完成 | 4.5，15/15 三重比对全绿；来源与修改记录见 3.2 与 `benchmarks/level4/SOURCES.md` |
| §10 至少 20 项真实 RTL CUDA 测试 | 达成（40 项） | 4.6 |
| §10 不得手工改写为专用硬件 | 遵守 | 3.1 与 3.2，全部经 CuPBoP schedule 2 编译；Level 4 的 26 个 vendored 文件里 20 个与上游逐字节一致 |
| §10 记录输入规模 / Block Size / 源码修改 | 完成 | 第 3 节、3.1 与 3.2 |
| §10 合法使用 Benchmark 并记录许可证 | 完成 | 3.2；许可证全文在 `benchmarks/level4/*/LICENSE` 与 `licenses/level4/`；`THIRD_PARTY_NOTICES.md` §2.1 |
| §9 差分验证（CPU golden + 独立功能模拟器 + RTL） | 完成 | 第 2 节，每项三重比对 |
| §9 不得用 CPU 回退或行为级模型代替 RTL | 遵守 | 每项 RTL 侧都是 Verilator 跑真实 RTL |
| 门禁（lint / 综合兼容 / ISA） | 完成 | 4.1 |

---

## 8. 未完成与限制

### 8.1 本阶段未做 / 未覆盖

* **`atomic_cas`** 未通过，见 4.6。这是唯一未通过的 benchmark。
* **浮点超越函数**：`expf` 仍无 RTL 覆盖（RTL 的 `gpu_sfu.sv` 没有 exp 单元）。
  Level 3 全部整数化（见 3.1）。Level 4 的 `rodinia_nn` 覆盖了 `sqrt`，但输入是
  毕达哥拉斯三元组，平方根结果精确，所以**没有检验 `fsqrt` 的舍入**。
* **FPU 除法与 FMA 的舍入正确性仍未确证**：`rodinia_hotspot` 确实在 RTL 上执行了
  四次 `fdiv.s`（`step/Cap`、`1/Rx`、`1/Ry`、`1/Rz`）以及双精度的
  `fadd.d` / `fsub.d` / `fmul.d` 与两个方向的 `fcvt`，并且与 CPU golden 一致；
  但该 benchmark 显式加了 `-ffp-contract=off`，因此**没有覆盖 `fmadd.s` / `fmadd.d`**，
  其余 benchmark 的乘加在整数值浮点下恰好精确，也检验不到舍入。
* **Level 4 的数据集规模很小**（为塞进 minimal 配置的 16 KiB shared memory 与
  128 线程 block 上限而选），**不构成性能结果**，也不能说明这些套件在更大规模下的
  行为。
* **Level 4 只覆盖了四个套件的一小部分**：Rodinia 3 项、PolyBench/GPU 7 个 kernel
  （gemm / gesummv / syrk / 2DConvolution / bicg×2 / mvt×2）、Hetero-Mark 2 项、
  CUDA Samples 2 项。spec §10 只要求「使用公开 Benchmark」，未规定覆盖率。

### 8.2 设计限制（继承自 Phase 6，未变）

* 全局 AMO 在内存执行，不在 L2 内。
* 跨核一致性只对通过内存同步的程序成立；真正并发的读写可能看到任一值。
* LR/SC 保留是核内的。
* 缓存一次只处理一个请求。
* 缓存无法感知 host 对内存的改写，只能靠每次 launch 的全量冲刷。

### 8.3 Phase 4 / Phase 6 遗留项

**本阶段关闭的**：

* `vx_shfl_*` 无差分覆盖 —— `28a7160` 在参考模型中按 `gpu_sfu.sv` 的 `eval_lane`
  逐条实现 `vx_shfl_up/down/bfly/idx`，`warp_shuffle` 三重比对全绿。

**仍未解决（不得声称已解决）**：

* `vx_pred` 的架构语义（当前实现为「谓词寄存器、无人消费」）。
* `fu_round_pack` 的 `w==0 && stk_in` 防御分支未做可达性断言。
* split 时 `M==0` 未特殊处理。
* 记分牌在 warp 退役时清 pending 的残留冒险（`gpu_scoreboard.sv:92-97` 在 warp 失活时
  清空 pending 掩码，但迟到的写回仍会到达，可能清掉新指令的 pending 位）。
* `vx_wgather` / `vx_tex` 未实现；`CUSTOM1`(0x2B) 整体 illegal；`aq` / `rl` 被忽略。

### 8.4 仍未完成的 Phase 5

* 存储器宏映射（2R1W → 2×1R1W 复制 + 深度/宽度分解包装）。
* 完整综合产物（`synth.v` / `synth.json` / `synth.sdc` / `synthesis.log` /
  `cell_statistics.json` / `area_report.json`）。
* `scripts/synth_asic.sh`（spec §24）。
* `docs/phase5_synthesis.md`。

阻塞点不变：Nangate45 只有 1RW FakeRAM，无法物理实现 4 读口寄存器堆；ASAP7 的
`fakeregfile_*` 是 1R1W 可用但 4 读口需 4 份复制；FakeRAM 没有 GDS，ASAP7 附带的
Verilog 行为模型与 liberty 引脚不一致且写模型是 OR，门级仿真缺可用宏模型。

### 8.5 知识产权边界

本阶段没有读取或复制 Vortex RTL（`hw/`）与 SimX（`sim/`）。参考模型的
`vx_shfl_*` 语义取自本项目自己的 `rtl/execution/gpu_sfu.sv` 与 `spec/isa.md`。
**不得据此声称完成严格洁净室开发** —— 边界与依据见 `IP_PROVENANCE.md`、
`ORIGINALITY_REPORT.md`、`THIRD_PARTY_NOTICES.md`。

---

## 9. 复现命令

```bash
export VERILATOR=$HOME/tools/verilator-5.046/bin/verilator
export OBJCACHE=""
export JOBS=2

# 门禁
bash scripts/lint_rtl.sh minimal
bash scripts/lint_rtl.sh standard
bash scripts/lint_rtl.sh performance
bash scripts/check_synth_compat.sh minimal /tmp/gpgpu-elab
bash scripts/check_synth_compat.sh standard /tmp/gpgpu-elab-std
bash tests/isa/run_tests.sh minimal
bash tests/isa/run_tests.sh standard

# 单个 benchmark（编译 + RTL 仿真 + 参考模型 + 三重比对）
bash tests/bench/run_bench.sh level2/shared_memory minimal
bash tests/bench/run_bench.sh level2/multi_core standard

# 全量（Level 1/2/3）
for b in level1/vecadd level1/saxpy level1/int_arith level1/fp32_arith \
         level1/memcopy level1/thread_indexing level1/branch_divergence \
         level2/shared_memory level2/reduction level2/prefix_sum level2/transpose \
         level2/histogram level2/atomic_add level2/warp_shuffle level2/multi_block \
         level3/naive_gemm level3/tiled_gemm level3/softmax level3/layernorm \
         level3/conv2d level3/stencil level3/bfs level3/spmv level3/attention; do
  bash tests/bench/run_bench.sh $b minimal
done

# 全量（Level 4 公开 Benchmark）
for b in level4/rodinia_pathfinder level4/rodinia_hotspot level4/rodinia_nn \
         level4/polybench_gemm level4/polybench_gesummv level4/polybench_syrk \
         level4/polybench_conv2d level4/polybench_bicg_k1 level4/polybench_bicg_k2 \
         level4/polybench_mvt_k1 level4/polybench_mvt_k2 \
         level4/cudasamples_vectoradd level4/cudasamples_matrixmul \
         level4/heteromark_fir level4/heteromark_hist; do
  bash tests/bench/run_bench.sh $b minimal
done

# 卡死定位：+TRACE_WARP 打印指定 warp 在一个周期窗口内的全部阻塞原因
OUT=build/bench/level2_shared_memory_minimal
sed -i 's/^+MAX_CYCLES=.*/+MAX_CYCLES=200000/' $OUT/launch.args
PLUSARGS=(); while IFS= read -r l; do [ -n "$l" ] && PLUSARGS+=("$l"); done < $OUT/launch.args
bash sim/verilator/run_sim.sh minimal $OUT/image.hex "${PLUSARGS[@]}" \
  +TRACE_WARP +WDBG_WARP=0 +WDBG_FROM=157000 +WDBG_TO=157500
```

`run_bench.sh` 每次都重新编译，避免陈旧产物。服务器上没有 `python`，脚本里用的是
`python3`。
