# FPGA 主机端驱动与板级测试程序

本目录是 Phase 9 的**主机侧**交付物：寄存器映射的 C 库、板级测试程序、
构建脚本、自测脚本和说明文档。

## 0. 状态声明（必读）

* **本次没有做任何板级验证。** 共享的 Alveo V80 没有获得烧写授权，本卡
  从未被刷入我们的设计，本目录里的任何程序都没有在真实硬件上运行过。
* `sim` 后端是**寄存器块 + 设备内存的进程内模型**，它**不是 RTL 仿真**，
  也**不执行任何 kernel**。它只能验证主机侧代码路径（装载镜像、编程 DCR、
  发起 launch、轮询完成、读回结果窗口、与 CPU golden 比对）。
* 因此：**`sim` 模式下通过，不等于板级验证通过，更不能推出 RTL 是对的。**
  项目规范要求的分级结论里，本目录只支持"主机侧工程准备完成"这一级。

## 1. 目录内容

| 文件 | 说明 |
|------|------|
| `gpgpu_fpga_host.h` | 寄存器映射、API 声明、错误码 |
| `gpgpu_fpga_host.c` | 驱动实现，含 `mmio` 与 `sim` 两个后端 |
| `gpgpu_board_test.c` | 板级测试主程序：装载 → 编程 → launch → 读回 → 比对 |
| `Makefile` | Linux x86_64 构建（`-Wall -Wextra -Werror`） |
| `selftest.sh` | 构建并在 `sim` 后端下跑四项板级测试 |
| `golden.py` | 辅助脚本：准备工件 + 生成/校验 CPU golden |
| `README.md` | 本文档 |

`build/` 是本地构建与自测产生的目录（目标文件、`make` 的产物、自测工件），
不是交付物；`make clean` 会删除它。

## 2. 寄存器映射

AXI4-Lite 从机，32 位数据，16 位字节地址。下表与
`gpgpu_fpga_host.h` 中的宏**逐字节一致**。

| 偏移 | 名称 | 属性 | 含义 |
|------|------|------|------|
| 0x000 | `MAGIC` | RO | `0x47505531` |
| 0x004 | `VERSION` | RO | `0x00010000` |
| 0x008 | `CAPS0` | RO | [7:0]=NUM_CORES，[15:8]=NUM_WARPS，[23:16]=THREADS_PER_WARP，[31:24]=NUM_LANES |
| 0x00C | `CAPS1` | RO | [7:0]=MEM_BEAT_BYTES，[15:8]=PMU_EVENTS，[31:16]=0 |
| 0x010 | `SCRATCH` | RW | 任意值 |
| 0x014 | `CTRL` | RW | bit0=软复位（电平，写 1 置位/写 0 释放），bit1=`pmu_clear`（脉冲），bit2=launch（脉冲） |
| 0x018 | `STATUS` | RO | bit0=busy，bit1=halted，bit2=dcr_ready，bit3=launch_ready，bit4=host window busy，bit5=内存后端报错出现过 |
| 0x01C | `DCR_ADDR` | RW | [11:0] |
| 0x020 | `DCR_DATA` | RW | 写该寄存器即发出一次 DCR 写（`dcr_addr`=`DCR_ADDR`，`dcr_data`=写入值） |
| 0x024 | `PMU_SEL` | RW | [3:0] |
| 0x028 | `PMU_DATA` | RO | 32 位计数器 |
| 0x02C | `CTA_DONE` | RO | 32 位 |
| 0x030 | `ERR_CODE` | RO | |
| 0x034 | `ERR_PC_LO` | RO | |
| 0x038 | `ERR_PC_HI` | RO | |
| 0x03C | `ERR_INSTR` | RO | |
| 0x040 | `MCYCLE_LO` | RO | 读它会锁存 `mcycle` 高 32 位 |
| 0x044 | `MCYCLE_HI` | RO | 返回锁存的高 32 位 |
| 0x048 | `MINSTRET_LO` | RO | 读它会锁存 `minstret` 高 32 位 |
| 0x04C | `MINSTRET_HI` | RO | 返回锁存的高 32 位 |
| 0x050 | `AP0_BASE_LO` | RW | aperture 0 的 GPU 地址，默认 0 |
| 0x054 | `AP0_BASE_HI` | RW | |
| 0x058 | `AP0_BYTES_LO` | RO | aperture 0 字节数 |
| 0x05C | `AP0_BYTES_HI` | RO | |
| 0x060 | `AP1_BASE_LO` | RW | aperture 1 的 GPU 地址，默认 `0x180000000` |
| 0x064 | `AP1_BASE_HI` | RW | |
| 0x068 | `AP1_BYTES_LO` | RO | aperture 1 字节数 |
| 0x06C | `AP1_BYTES_HI` | RO | |
| 0x070 | `WIN_BASE_LO` | RW | host window 起始的**物理**偏移，4 KiB 对齐 |
| 0x074 | `WIN_BASE_HI` | RW | |
| 0x078 | `MEM_ERR_CNT` | RO | 未命中任何 aperture 的访问次数 |
| 0x080 | `AP2_BASE_LO` | RW | aperture 2 的 GPU 地址，默认 `0xffd80000` |
| 0x084 | `AP2_BASE_HI` | RW | |
| 0x088 | `AP2_BYTES_LO` | RO | aperture 2 字节数 |
| 0x08C | `AP2_BYTES_HI` | RO | |
| 0x07C | `LAUNCH` | WO | 写 1 触发一次 launch（等价于 `CTRL` bit2） |
| 0x1000..0xFFFF | host window | RW | 60 KiB，32 位字访问，物理偏移 = `WIN_BASE` + (addr - 0x1000) |

### 2.1 地址变换

主机侧必须与 RTL 完全一致地实现这条规则（`gpgpu_fpga_translate()`）：

```c
if (gpu_addr >= AP0_BASE && gpu_addr - AP0_BASE < AP0_BYTES)
    phys = gpu_addr - AP0_BASE;
else if (gpu_addr >= AP1_BASE && gpu_addr - AP1_BASE < AP1_BYTES)
    phys = AP0_BYTES + (gpu_addr - AP1_BASE);
else if (gpu_addr >= AP2_BASE && gpu_addr - AP2_BASE < AP2_BYTES)
    phys = AP0_BYTES + AP1_BYTES + (gpu_addr - AP2_BASE);
else
    /* 不命中：硬件递增 MEM_ERR_CNT，GPU 收到错误响应 */
```

物理设备内存是 `AP0_BYTES + AP1_BYTES + AP2_BYTES` 的拼接，**aperture 0 在前**。
三个 aperture 的大小都是 RTL 的构建期参数，**主机从 `AP0_BYTES_*` /
`AP1_BYTES_*` / `AP2_BYTES_*` 读出来**，不假设数值；放不下的镜像会直接报错退出。

### 2.2 DCR 地址

与 `sim/verilator/tb/gpu_tb.sv` 完全一致：

```text
0x010 STARTUP_ADDR_LO  0x011 STARTUP_ADDR_HI
0x012 KERNEL_ENTRY_LO  0x013 KERNEL_ENTRY_HI
0x014 STARTUP_ARG_LO   0x015 STARTUP_ARG_HI
0x016 BLOCK_DIM_X      0x017 BLOCK_DIM_Y     0x018 BLOCK_DIM_Z
0x019 GRID_DIM_X       0x01A GRID_DIM_Y      0x01B GRID_DIM_Z
0x01C LMEM_SIZE        0x01D BLOCK_SIZE      0x024 ENTRY_WARPS
```

写一个 DCR 的时序：先写 `DCR_ADDR`，等 `STATUS.dcr_ready`（bit2），
再写 `DCR_DATA`（这一次写就发出一次 DCR 写），再等 `dcr_ready` 回来。

## 3. 内存布局：三个 aperture（RTL 作者必读）

工件由 `tools/host/gpgpu_host.py prepare` 产生，它给出的 GPU 地址是固定的：

| 区域 | GPU 地址 | 大小 | 归属 |
|------|----------|------|------|
| kernel 参数块 | `0x00100000` | 112 B（vecadd） | AP0 |
| 输入/输出 arena | `0x00200000` 起，64 B 对齐 | 随问题规模增长，见 3.1 | AP0 |
| kernel 映像 | `0x180000000` | 12.5 KiB（vecadd） | AP1 |
| TLS 区 | `0x180003150` | 9216 B（128 线程 × 72 B） | AP1 |
| 每线程栈区 | `0xffd80000`..`0xfff80000` | 2 MiB | AP2 |

这与 testbench 的结构一致：地址 0 开始的平坦窗口，加上 `0x180000000` 处的
64 KiB 稀疏页（见 `sim/verilator/tb/gpu_tb.sv` 头部注释）。三个 aperture
正好把三段地址分开：

| aperture | base | bytes（bring-up 构建） | 覆盖 |
|----------|------|------------------------|------|
| AP0 | `0x0` | 8 MiB（`0x800000`） | kargs + arena |
| AP1 | `0x180000000` | 1 MiB（`0x100000`） | kernel 映像 + TLS |
| AP2 | `0xffd80000` | 2 MiB（`0x200000`） | 每线程栈 |

AP2 恰好盖住栈区：`0xffd80000 + 0x200000 = 0xfff80000`。

aperture 的大小是 RTL 的构建期参数，**主机从 `AP*_BYTES_*` 寄存器读出来**，
不硬编码；三个 base 是命令行参数（`--ap0-base` / `--ap1-base` /
`--ap2-base`，默认 `0x0` / `0x180000000` / `0xffd80000`）。
**任何工件地址落不进 aperture 时，程序会打印出错的地址并以非零码退出**，
不会"看起来成功"。

### 3.1 容量上限（片上 URAM 后端）

片上后端是 URAM：器件有 463 个 URAM tile，合计约 16.6 MiB，GPU 的 cache
还要分走一部分。所以必须满足

```text
AP0_BYTES + AP1_BYTES + AP2_BYTES  <=  16.6 MiB - cache 占用
```

bring-up 构建的取值是 8 + 1 + 2 = 11 MiB，给 cache 留约 5.6 MiB。
随问题规模增长的是 AP0 里的 arena；本机用
`tools/host/gpgpu_host.py prepare` 实测的 arena 末端地址：

| benchmark | 默认规模 | arena 字节数 | 末端地址 |
|-----------|----------|---------------|----------|
| vecadd | `N_ELEMENTS=1024` | 12288 | `0x203000` |
| reduction | `N=256` | 1088 | `0x200440` |
| shared_memory | `N=256` | 2048 | `0x200800` |
| naive_gemm | `N=16` | 3072 | `0x200c00` |

（`tools/host/gpgpu_host.py` 自己还有一个 `ARENA_LIMIT = 0x01000000`
的上限，那是 testbench 平坦窗口（16 MiB）的大小，不是这四个 benchmark
实际用到的量。）

当某个 benchmark 的 arena 超过 AP0（也就是超过片上 URAM 预算）时，就只能
用**缩小的问题规模**跑；**缩小规模后的 `SIM-PASS` 完全不能推广到默认规模**，
它只说明被缩小的那个规模在模型里跑通了。

缩小规模是命令行选项（不改 benchmark 源码，只覆盖它的模块级常量）：

```bash
python3 fpga/xilinx/host/golden.py \
    --bench benchmarks/level1/vecadd/bench.py \
    --outdir build/selftest/vecadd_small \
    --set N_ELEMENTS=256
```

可以再加一个容量预算，让工具在放不下时直接报错而不是跑到一半才失败：

```bash
    --max-arena-bytes 1048576
```

本目录的四个 benchmark 对应的规模常量：`vecadd` 用 `N_ELEMENTS`，
其余三个用 `N`。

## 4. 构建

Linux x86_64：

```bash
cd fpga/xilinx/host
make                 # 库 + 板级测试程序（只有 sim 后端）
make mmio            # 额外编译带 /dev/mem 真实后端的版本
make clean
```

编译选项为 `-std=c11 -O2 -Wall -Wextra -Werror -pedantic`，无警告。
`mmio` 后端需要 `<sys/mman.h>`（Linux/glibc）；没有定义
`GPGPU_FPGA_MMIO` 时该后端不参与编译，运行时会明确报
"this build has no mmio backend"。

## 5. 准备工件

真实工件（需要 CUDA 工具链编译出 kernel）：

```bash
# 用仓库自带的 scripts/gpgpu-cc 编译，或直接用现成的 kernel 二进制
python3 tools/host/gpgpu_host.py prepare \
    --bench benchmarks/level1/vecadd/bench.py \
    --outdir build/selftest/vecadd \
    --build-dir build/bench/vecadd_minimal/build \
    --config minimal \
    --elf   build/bench/vecadd_minimal/build/vecadd.elf \
    --vxbin build/bench/vecadd_minimal/build/vecadd.vxbin
```

产物：`image.hex`（平坦镜像，32 位字，可带 `@addr` 指令）、`program.sparse`
（稀疏 kernel 映像，绝对地址）、`regions.map`（栈/TLS 区）、`launch.args`、
`ref.args`、`launch.json`。

`golden.py` 在此基础上再生成 `golden.hex`（结果窗口的 CPU golden，一行一个
32 位十六进制字），并且**用 `tools/host/gpgpu_host.py` 自己再校验一遍**：
它把 golden 冒充成 RTL dump 去跑共享工具的 `check`，共享工具必须报告
"words match the CPU golden"，否则脚本报错退出。这样两边不会各算各的。

```bash
# 有 kernel 二进制：真实工件
python3 fpga/xilinx/host/golden.py \
    --bench benchmarks/level1/vecadd/bench.py \
    --outdir fpga/xilinx/host/build/selftest/vecadd \
    --elf   benchmarks/level1/vecadd/vecadd.elf \
    --vxbin benchmarks/level1/vecadd/vecadd.vxbin

# 没有 kernel 二进制：合成工件（只有 CPU golden 是真的）
python3 fpga/xilinx/host/golden.py \
    --bench benchmarks/level2/reduction/bench.py \
    --outdir fpga/xilinx/host/build/selftest/reduction

# 缩小问题规模（benchmark 的模块级常量），并给出容量预算
python3 fpga/xilinx/host/golden.py \
    --bench benchmarks/level2/reduction/bench.py \
    --outdir fpga/xilinx/host/build/selftest/reduction_small \
    --set N=128 --max-arena-bytes 1048576
```

## 6. 运行

### 6.1 `sim` 后端自测（不需要板卡）

```bash
cd fpga/xilinx/host
./selftest.sh
```

脚本会构建程序，然后依次跑四项板级测试，每一项都现场生成 golden；每一项
都跑两遍：默认规模，和缩小后的规模（`--set`），用来演示容量约束下的用法。
输出末尾固定带提醒：这些结果来自进程内模型，**不是板级验证，对 RTL 没有任何
结论**；缩小规模跑通**也不能**说明默认规模能跑通。

单独跑一项：

```bash
./build/sim/gpgpu_board_test build/selftest/vecadd \
    --backend sim --golden build/selftest/vecadd/golden.hex --load-golden
```

aperture 大小由 `--ap0-bytes` / `--ap1-bytes` / `--ap2-bytes` 指定（只对
`sim` 后端有效，模型默认就是 RTL bring-up 构建的 8 MiB / 1 MiB / 2 MiB；
`mmio` 后端一律从设备寄存器读）。程序还会打印装载后的镜像用到的最高物理
偏移，可以直接和片上 URAM 预算比较。

`--load-golden` 只在 `sim` 后端可用：模型不执行 kernel，所以它把 CPU golden
写进结果窗口，仅仅为了让"读回 + 比对"这条路径能被走到。程序会明说这一点，
结果行里也带 `note=model-only-no-kernel-executed-not-a-board-verification`。
为避免误认，`sim` 模式下读回结果写成 `out.sim.rtl`（不是 `out.rtl`），
只有 `mmio` 后端才写 `out.rtl`/`exit.rtl`。

### 6.2 真实板卡（`mmio` 后端）

**本阶段没有执行过下面的任何命令。** 真要跑，需要：

1. **烧写授权**：共享板卡，`sudo ami_tool cfgmem_program -d 15:00.0 -t primary
   -i <design>.pdi -p 0`，**需要负责人明确批准**；
2. **重启主机**：卡从 PDI 启动；
3. **root 权限**：本机没有 XRT（`xbutil`/`xocl` 都不存在），MMIO 只能
   `open("/dev/mem")` + `mmap()` PCIe BAR，需要 root
   （某些内核还需要 `CAP_SYS_RAWIO` 或解除 lockdown）；
4. 知道**寄存器块在 BAR 里的偏移**（BAR 由 `/sys/bus/pci/devices/<BDF>/resource`
   自动定位，块内偏移用 `--bar-offset` 指定）。

命令形式：

```bash
make mmio
./build/mmio/gpgpu_board_test build/selftest/vecadd \
    --backend mmio --bar 0000:15:00.0 --bar-offset 0x0 \
    --golden build/selftest/vecadd/golden.hex
```

`mmio` 后端下程序会读回结果窗口和退出邮箱（`0x8348`），并把结果写成
`out.rtl` / `exit.rtl`，正好是 `tools/host/gpgpu_host.py check` 需要的格式，
因此在板卡上跑完之后可以直接用共享工具复核：

```bash
python3 tools/host/gpgpu_host.py check --bench benchmarks/level1/vecadd/bench.py \
    --outdir build/selftest/vecadd
```

## 7. 四项板级测试对应的 benchmark 目录

| 板级测试 | 目录 | 规模常量 | 选择理由 |
|----------|------|----------|----------|
| Vector Addition | `benchmarks/level1/vecadd` | `N_ELEMENTS` | 规范 level 1 的向量加；N=1024，grid 32×32 线程，输出 4 KiB，窗口装得下 |
| Reduction | `benchmarks/level2/reduction` | `N` | 规范 level 2 的并行归约；4 block × 64 线程，输出只有 16 个字 |
| Shared Memory | `benchmarks/level2/shared_memory` | `N` | 规范 level 2 的共享内存；块内反转型访存，直接压 `__shared__`/barrier |
| GEMM | `benchmarks/level3/naive_gemm` | `N` | 规范 level 3 的 GEMM；N=16 的朴素矩阵乘，4 block × 64 线程，输出 1 KiB。`benchmarks/level3/tiled_gemm` 是分块版本，需要二维 block（8×8），可作为补充用例 |

四项测试都只依赖 `bench.py` 描述的启动契约和 CPU golden，与具体 kernel
二进制的编译状态无关。"规模常量"一列就是 §3.1 里 `--set` 要覆盖的名字。

## 8. 已知边界

* 数据通路只有 host window（60 KiB）一条：装载 16 MiB 的平坦镜像需要约 273
  次窗口重定位，在真实 PCIe 上会很慢。本寄存器映射里没有 DMA 引擎寄存器，
  所以 `gpgpu_fpga_h2c/c2h` 建立在 window 之上；
  `fpga/xilinx/plan/host_driver_plan.md` 里描述的 QDMA 通路与这套寄存器
  映射对不上（没有描述符/门铃寄存器），需要软件 track 另行决策。
* `sim` 后端的物理内存是稀疏页表（64 KiB 页，与 testbench 一致），
  所以模型里即使把 aperture 调大也不会真的占那么多内存；
  真实硬件上是实打实的 `AP0_BYTES + AP1_BYTES + AP2_BYTES`。
* `sim` 后端不模拟 kernel 执行、不模拟 barrier/atomic、不模拟 cache，
  也不等价于任何 RTL 行为；它只实现寄存器语义与三个 aperture 的地址变换。
* **容量**：片上 URAM 后端一共约 16.6 MiB（463 个 tile），bring-up 构建的
  三个 aperture 已经用掉 11 MiB；arena 放不下时只能用缩小的问题规模，
  而缩小规模的 `SIM-PASS` 不能推广到默认规模。默认规模要用 DDR 后端。
* 未做板级验证，未测得任何时序、带宽或内核执行时间。
