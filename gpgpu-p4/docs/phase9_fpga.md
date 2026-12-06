# Phase 9：FPGA 工程（AMD Alveo V80）

本文件记录 Phase 9 的实际完成状态。项目规范 §11 要求提供 FPGA 顶层 RTL、AXI
接口、PCIe 接口、DDR/HBM 接口、FPGA 存储包装、时钟复位、约束、综合脚本、
布局布线脚本、Bitstream 生成、主机驱动与板级验证，并**明确区分**工程准备、
综合通过、布局布线通过、Bitstream 生成和实体板卡验证五级状态。

## 0. 状态分级（先读这一节）

| 级别 | 本项目状态 | 依据 |
|------|-----------|------|
| FPGA 工程准备完成 | **是** | RTL、BD、XDC、配置、构建入口、主机驱动、四项板级测试程序全部就位，见 §2/§7 |
| 综合通过 | **是** | `synth_1` Complete，0 error；见 §6.3 |
| 布局布线通过 | **是** | `route_design` 完成，0 error，post-route DRC 1709 条全部为 Warning；见 §6.4 |
| Bitstream 生成 | **是** | `write_device_image completed successfully`，PDI 19.10 MB；见 §6.5 |
| 时序收敛 | **否** | impl WNS −30.052 ns @ 100 MHz，可达 24.968 MHz；这是 `uram` 配置，见 §6.6 |
| 时序收敛（AVED 10 MHz 外壳配置） | **是** | 布线后 WNS +0.870 ns / TNS 0.000 / WHS +0.010 / THS 0.000 @ 10 MHz；见 §10.8 |
| 实体板卡验证（`uram` 配置） | **否** | 该配置没有 PCIe 与主机通路，结构上不可能上板；详见 §2.2 |
| 实体板卡验证（AVED 外壳配置） | **是** | 10 MHz 镜像已烧入 partition 0 并热重编程；寄存器、DMA 与四项 CUDA benchmark 全部在实体卡上实跑，结果窗口与 CPU golden 逐字一致，见 §10.9 |

**板级数据已经测得。** 规范 §11 要求报告的 Kernel Execution Time、Memory
Bandwidth、Host-Device Transfer Time 三项均来自实体板卡实跑，见 §10.9。§6.2 的
周期数是 RTL 仿真结果，§10.7 的 AXI4 后端仿真同样不是硬件执行时间。板级验证的
范围与限制见 §10.9 末尾，本轮部署中发生的问题见 §10.10。

## 1. 目标与工具

| 项 | 值 |
|----|----|
| 器件 | AMD Alveo V80，Versal AI Core VC1902 |
| Part | `xcv80-lsva4737-2MHP-e-S` |
| 工具 | Vivado 2024.1（`/opt/Xilinx/Vivado/2024.1/bin/vivado`，不在 PATH） |
| 构建机 | `build-host.example.invalid`，96 核 / 125 GB |
| 硬件配置 | `minimal`（`configs/minimal.json` → `scripts/gen_config.py`） |
| 平台 | `uram`：片上 URAM 设备内存 + 片上主机替身，无 PCIe |

## 2. 设计组成

### 2.1 RTL

| 文件 | 作用 |
|------|------|
| `fpga/xilinx/rtl/gpgpu_fpga_top.sv` | GPU + 寄存器块 + 设备内存后端，可参数化选后端 |
| `fpga/xilinx/rtl/gpgpu_fpga_csr.sv` | AXI4-Lite 从机寄存器块（36 个寄存器 + 60 KiB 主机窗口） |
| `fpga/xilinx/rtl/gpgpu_devmem.sv` | 片上 URAM 设备内存后端 |
| `fpga/xilinx/rtl/gpgpu_mem_to_axi4.sv` | AXI4 master 设备内存后端（面向板载 DDR） |
| `fpga/xilinx/rtl/gpgpu_host_stub.sv` | bring-up 用的片上 AXI4-Lite 主机替身 |
| `fpga/xilinx/rtl/gpgpu_platform_top.sv` | 平台顶层：BD wrapper + 主机替身 + GPU |
| `rtl/technology/fpga/gpu_sram_1rw.sv` | 1RW 存储包装的 FPGA 推断映射 |
| `rtl/technology/fpga/gpu_sram_1r1w.sv` | 1R1W 存储包装的 FPGA 推断映射 |

寄存器映射、三 aperture 地址变换、DCR 地址见
`fpga/xilinx/host/README.md` §2；该表与 `gpgpu_fpga_csr.sv` 的 `localparam`
已逐条核对一致（36 个寄存器、窗口偏移 0x1000、15 个 DCR 地址）。

### 2.2 为什么 bring-up 配置不用 PCIe

AVED 平台由它自己的 Makefile 流程组装（`hw/amd_v80_gen5x8_24.1/src/bd/create_bd_design.tcl`），
GPU 必须 patch 进它的 block design；board part 需要
`set_param board.repoPaths` 注册；vendor 的引脚/时钟约束不能复制进仓库；三时钟域
还需要 Clocking Wizard 加 CDC 分析。因此 `fpga/xilinx/config/v80_gpu_aved.tcl`
只记录生产配置的形状并以 `error` 退出，`scripts/build_fpga.sh --platform aved`
会明确失败。bring-up 配置改用片上 URAM + 片上主机替身，理由是：V80 board part
没有用户 LED，且这个配置没有 PCIe，若 AXI-Lite 从口上没有主机，优化器会把整个
寄存器块、设备内存和 GPU 删掉，资源与时序报告会描述一个空设计。

### 2.3 主机替身

`gpgpu_host_stub.sv` 是一个 AXI4-Lite master，命令列表是步进索引的函数（综合成
小 ROM，无 `initial`、无外部文件），43 步：读 MAGIC/CAPS0/AP0_BYTES/AP1_BYTES →
SCRATCH 写读回 → WIN_BASE=0 → 窗口写 3 个字并读回 → 15 个 DCR 写 → LAUNCH →
轮询 STATUS bit1（halted，超时 1048576）→ 读 ERR_CODE/ERR_INSTR/MCYCLE/MINSTRET/
MEM_ERR_CNT → 读 PMU 0 与 13。设备内存零初始化，首次取指返回 `0x00000000`，
预期核在此 halt。`signature`/`mismatch`/`poll_timeout`/`done`/`last_rdata`
带 `keep` 属性。

它**不是**主机驱动的替代品，也**不是** RTL 验证：它只能跑在包含它的那个 device
image 内部，没有主机就读不回它产生的任何东西。生产配置里不实例化它。

## 3. FPGA 存储包装

### 3.1 为什么需要单独一套

`rtl/technology/generic/` 的行为级模型把 `rdata` 的异步复位和数组写在同一个
`always_ff` 里：

```systemverilog
always_ff @(posedge clk or negedge rst_n)
  if (!rst_n) begin rvalid <= 0; rdata <= '0; end
  else begin rvalid <= en & ~we; if (en) rdata <= mem[addr]; ... end
```

Xilinx BRAM/URAM 无法实现「读数据寄存器带异步复位」，Vivado 因此推不出 RAM 原语，
会退回 fabric 触发器或分布式逻辑。对 32 个 bank 的寄存器堆，这就是「几个 RAM
tile」和「几万个触发器」的差别。

FPGA 版去掉该复位。契约不要求 `rdata` 复位：`rdata` 只在 `rvalid` 标记的
那一拍有意义，而本项目所有使用者（`gpu_regfile_lane`、`gpu_cache_tag`、
`gpu_cache_data`）要么按 `rvalid` 门控，要么自带只在发起读时才装载的保持寄存器。

### 3.2 不设 `ram_style`

包装上**故意不设** `ram_style`，让 Vivado 按规模自选：32×64 的寄存器堆 bank 走
LUTRAM，256×512 的 L2 数据阵列走 BRAM。唯一强制 URAM 的是设备内存
`gpgpu_devmem.sv`（`(* ram_style = "ultra" *)`）。

实测 Vivado 的选择与这一预期**不完全一致**：1024 深的 SMEM bank 被判为「太浅，
不适合 URAM」而落到 BRAM（见 §6.3），寄存器堆 bank 也被映射成 BRAM 并给出
`Synth 8-7052`（读数据寄存器未能合并进 BRAM 的可选输出寄存器）。这两点都会影响
时序，如实记录在 §6。

### 3.3 行为等价性回归

`FPGA_MEM=1` 分支（`sim/verilator/run_sim.sh`）让 Vivado 实际使用的
存储映射能被同一批 benchmark 回归验证，而不是「能综合就算过」。成对回归方法：
每个 benchmark 先用 generic 包装跑一遍，再用 `FPGA_MEM=1` 跑一遍，比较两侧
`sim.log` 里的 `TB_RESULT` 行（含 `cycles`、`minstret`、`err_code`、
`err_pc`、`err_instr`、`cta_done`、`mem_errors`、`sparse_pages`）与
`TB_PASS`/`TB_FAIL`。

结果（`/tmp/gpgpu-p8b`，`minimal` 配置）：

| 项 | 值 |
|----|----|
| benchmark 目录总数 | 42 |
| 其中不是 benchmark（无 `.cu`） | 1（`level4/polybench_common`，只有 `polybench.c/h` 与 LICENSE） |
| 实际 benchmark | 41 |
| 两侧均通过且 `TB_RESULT` 逐字节相同 | **40** |
| 周期数/minstret 有差异 | **0** |
| FPGA 侧单独失败 | **0** |
| generic 侧就不通过（两侧一致） | 1（`level2/atomic_cas`，已知工具链限制） |

**结论：`rtl/technology/fpga/` 的两个包装与行为级数组在 40 个通过项上周期数与
指令数完全一致。** 这一条只证明存储包装的行为等价，不证明 FPGA 实现的时序或
功能正确性。

判定方法上有一个坑值得记下来：第一版比较脚本直接 diff 原始 `[tb]` 行，而那些
行里带着各自的输出目录名（`..._gen` vs `..._fpga`），于是 42 项全部被判成
「有差异」。重新判定时把目录名归一化后再比，才得到上表的结果。

## 4. 构建流程

规范 §24 的入口：

```bash
scripts/build_fpga.sh --config minimal --platform uram --stage all --jobs 24
```

`scripts/build_fpga.sh` 生成 RTL 配置包并选定 Vivado 配置文件；
`fpga/xilinx/scripts/build.sh` 负责环境与日志；
`fpga/xilinx/scripts/vivado_flow.tcl` 负责工程、文件集、block design、运行与报告。

stage 取值：`synth` / `impl` / `bitstream` / `all`。

## 5. 本轮修复

| commit | 内容 |
|--------|------|
| `86b58dd` | `vivado_flow.tcl` 真正应用 `VERILOG_DEFINES` |
| `f53f749` | `PROJECT_DIR` 跟随 `--out` 覆盖 |
| `c888f96` | 从 Vivado 报告里提取规范 §11 要求的指标 |

### 5.1 `verilog_define` 未生效（本次综合失败的根因）

第一次综合失败在 `ERROR: [Synth 8-439] module 'gpu_sram_1r1w' not found`
（`rtl/memory/gpu_cache_l1.sv:187`），并连带 `Synth 8-196`、
`Synth 8-6156`，整条 GPU 层次被丢掉。

根因不在 RTL：配置文件 `v80_gpu_uram.tcl` 里 `set VERILOG_DEFINES [list
GPGPU_FPGA_MEM]` 是设好的，但 `vivado_flow.tcl` 只有两处默认值判断，
**从来没有把这份列表交给 Vivado**。`GPGPU_FPGA_MEM` 未定义时
`rtl/technology/fpga/gpu_sram_1rw.sv` 与 `gpu_sram_1r1w.sv` 整个文件被
`ifdef` 空掉，而 generic/asic 四个同名文件又在文件集里被排除，于是所有实例化
都找不到模块。

修复后新增 `apply_verilog_defines`，在 `add_files` 之后以及 block design
生成之后各应用一次 `set_property verilog_define ... [get_filesets sources_1]`
（生成 block design 可能复位 fileset 属性），并把实际生效的值打印到日志。

### 5.2 `PROJECT_DIR` 与 `--out` 不一致

`v80_gpu_uram.tcl` 把 `PROJECT_DIR` 钉死在
`fpga/xilinx/build/gpu_uram/vivado_project`，而 `vivado_flow.tcl` 只让
`OUT_DIR` 跟随 `GPGPU_OUT_DIR`。结果是两个只差 `--out` 的构建共用一个工程
目录，后一个用 `create_project -force` 把前一个抹掉。修复后覆盖同时重新推导
`PROJECT_DIR`。

### 5.3 指标提取

流程原本只写自由格式报告，LUT/FF/BRAM/URAM/DSP、WNS、TNS 与可达频率都得人工
读。新增 `write_metrics`，对 `synth_1` 和 `impl_1` 各写一份报告并把数字回读
到 `fpga_metrics_<stage>.txt`；解析不到的行记 `n/a`，不猜。可达频率按
最差时钟算 `1000 / (period - WNS)` MHz。

标签列表必须用 `[list]` 构造：`{CLB Registers Slice Registers}` 这样的花括号
分组会被 `foreach` 重新拆成单个词，导致触发器数静默取到 CLB LUTs 那一行。这一
点已用合成的 Vivado 报告在 `tclsh8.6` 下验证过（FF 正确取到 98765 而不是
123456）。

### 5.4 寄存器行名与独立重抽脚本

第一次跑完时 `fpga_metrics_synth.txt` 的 `flip_flops` 是 `n/a`。原因不在报告，而在标签：
Versal 的 `report_utilization` 把寄存器行命名为 `Registers`（子行 `Register as Flip Flop`
与 `Register as Latch`），而指标提取只认 `CLB Registers` / `Slice Registers`。
`Registers` 已加到标签列表首位，它同时也能匹配 7 系列与 UltraScale 的写法。

同时新增 `fpga/xilinx/scripts/extract_metrics.tcl`：它不重跑综合与实现，只对已完成
的工程重写 `fpga_metrics_<stage>.txt`，并把 device image 复制到输出目录。三个指标 proc
仍然只有一份实现——该脚本从 `vivado_flow.tcl` 的 `metrics procs begin/end` 标记之间
读出并 `eval`。本轮两份指标文件就是用它重抽的。

## 6. 实测结果

### 6.1 Lint

| 检查 | 结果 |
|------|------|
| `verilator --lint-only -Wall --top-module gpgpu_fpga_top`（URAM 后端，`-DGPGPU_FPGA_MEM`） | rc=0，0 error |
| 同上 `-GMEM_BACKEND_AXI=1`（AXI4 后端） | rc=0，0 error |
| `verilator --lint-only --top-module gpgpu_host_stub` | rc=0，0 error |
| `gpgpu_fpga_top` 参数绑定（Vivado 日志实测） | `MEM_BACKEND_AXI=1'b0`、`AP0_BYTES=8388608`、`AP1_BYTES=1048576`、`AP2_BYTES=2097152`、`PMU_EVENTS=16` |

### 6.2 RTL 仿真（不是硬件数据）

`minimal` 配置下 41 项 benchmark 的 RTL 仿真全部有 `TB_RESULT` 记录；其中 40 项
通过。周期数是 RTL 仿真的周期数，**不能**当作硬件执行时间。逐项周期数见
`docs/phase7_report.md` 与本次回归的 `/tmp/p9reg2/*.key`。

### 6.3 综合

Vivado 2024.1，`synth_1` 完成，0 error。数字来自 `fpga_metrics_synth.txt`，
原始报告为 `logs/utilization_synth.rpt` 与 `logs/timing_summary_synth.rpt`。

| 指标 | 值 |
|------|----|
| Part | `xcv80-lsva4737-2MHP-e-S` |
| 时钟 | `clk_pl_0`，周期 10.000 ns（100 MHz） |
| CLB LUTs | 295,885 / 2,574,208（11.49%） |
| 触发器（Registers） | 42,792 / 5,148,416（0.83%） |
| Block RAM Tile | 332 / 3,741（8.87%），RAMB36E5 328 + RAMB18E5 8 |
| URAM | 352 / 1,925（18.29%） |
| DSP Slices | 57 / 10,848（0.53%），全部为 DSP58 |
| WNS | −24.234 ns |
| TNS | −18,225.164 ns |
| 可达频率 | 29.211 MHz |

### 6.4 布局布线

`impl_1` 走完 opt_design → place_design → phys_opt_design → route_design →
write_device_image，全程 0 error。数字来自 `fpga_metrics_impl.txt`。

| 指标 | 值 |
|------|----|
| CLB LUTs | 295,863 / 2,574,208（11.49%） |
| 触发器 | 42,711 / 5,148,416（0.83%） |
| Block RAM Tile | 332 / 3,741（8.87%） |
| URAM | 352 / 1,925（18.29%） |
| DSP Slices | 57 / 10,848（0.53%） |
| WNS | −30.052 ns |
| TNS | −119,259.469 ns |
| 可达频率 | 24.968 MHz |
| 保持时间 | WHS +0.010 ns，THS 0.000 ns（route 收敛后） |
| post-route DRC | 1709 条，**全部 Warning**，0 Error / 0 Critical |

`route_design` 的中间时序轨迹（`Route 35-416`）：

| 阶段 | WNS (ns) | TNS (ns) | WHS (ns) |
|------|----------|----------|----------|
| 5.1 Global Iteration 0 | −33.401 | −124,821.703 | −0.020 |
| 5.2 Global Iteration 1 | −32.493 | −124,467.753 | +0.010 |
| 5.3 Global Iteration 2 | −31.938 | −123,861.300 | +0.010 |
| 5.4 Global Iteration 3 | −31.588 | −123,738.254 | +0.010 |
| 5.5 Global Iteration 4 | −31.337 | −123,490.015 | +0.010 |
| 收敛后 | −30.854 | −123,336.002 | +0.010 |

post-route DRC 汇总（默认 ruledeck，Design State: Fully Routed，共 1709 条）：

| 规则 | 级别 | 描述 | 条数 |
|------|------|------|------|
| AVALXA-62 | Warning | RULE_CASC_F_M_L_NUM_URAM_MATRIX | 352 |
| REQPXA-244…265（14 条规则） | Warning | BRAM 未用地址位 self-mask | 各 64，共 896 |
| DPIR-3 | Warning | Asynchronous driver check | 143 |
| REQPXA-92 | Warning | WR_WIDTH_A_9_DINA_BWE_CONN | 64 |
| PDCNXA-2 | Warning | RAMB36_X9_DINPA_RAMB36 | 56 |
| DPOR-3 | Warning | Asynchronous load check | 38 |
| DPOP-5 | Warning | PREG Output pipelining | 37 |
| DPOP-6 | Warning | MREG Output pipelining | 37 |
| DPIP-3 | Warning | Input pipelining | 32 |
| PDCN-1569 | Warning | LUT equation term check | 21 |
| DPBU-4 | Warning | CLK pin needs to be connected to active signal | 14 |
| AVALXA-268 | Warning | CLK_DOM_COM_WF | 8 |
| AVALXA-272 | Warning | CLK_DOM_COM_WF | 8 |
| CSUC-1 | Warning | Unconnected channel | 3 |

### 6.5 Bitstream

| 产物 | 大小 | sha1 |
|------|------|------|
| `gpgpu_platform_top.pdi` | 19,095,296 B | `803da5632aaa4a6145b9ee8194a76edfcd169874` |
| `gpgpu_platform_top.xsa` | 2,818,050 B | `e1b1ebb2342d8f7eaae9e0033cd72cb3e28b2973` |

`write_device_image completed successfully`、`run impl_1 status: write_device_image Complete!`、
`FLOW_OK stage=all`，构建脚本退出码 `FPGA_EXIT=0`。`write_device_image` 耗时 CPU 9:30 /
elapsed 4:20，峰值内存 21,985 MB。

**没有烧写。** PDI 只生成在本机输出目录，没有执行 `ami_tool cfgmem_program`，板卡上运行的
不是本设计。

### 6.6 时序结论

**时序未收敛。** 100 MHz（10 ns）目标下 impl WNS = −30.052 ns、TNS = −119,259.469 ns，
可达频率 24.968 MHz。这与 Phase 8 的 ASIC 侧同源：DC 在 2 ns 目标下关键路径 85.53 ns、
slack −83.63 ns、1744 级逻辑。两条工具链指向同一个结构性问题（LSU 到共享内存宏的长组合
路径），不是靠优化能收敛的。

## 7. 主机侧

`fpga/xilinx/host/` 是主机侧交付物：寄存器映射 C 库、板级测试程序、Makefile、
自测脚本与说明文档。

- **板级验证已完成**（`qdma` 后端，10 MHz AVED 镜像）：寄存器、DMA 与四项
  benchmark 均在实体卡上实跑，见 §10.9。`sim` 后端仍是进程内模型，不执行
  kernel，它的通过不构成板级结论。
- `sim` 后端是寄存器块 + 设备内存的**进程内模型**，不是 RTL 仿真，不执行任何
  kernel。`sim` 模式下通过不等于板级验证通过。
- 四项板级测试已准备：Vector Addition = `benchmarks/level1/vecadd`、
  Reduction = `benchmarks/level2/reduction`、Shared Memory =
  `benchmarks/level2/shared_memory`、GEMM = `benchmarks/level3/naive_gemm`。
- 主机侧代码在 gcc 13.2.0（`-std=c11 -O2 -Wall -Wextra -Werror -pedantic`）下
  0 warning；`selftest.sh` 在 Git Bash 下 8/8 `SIM-PASS`（四项 × 默认/缩减
  规模），这只支持「主机侧工程准备完成」这一级。`qdma` 后端在 FPGA 服务器上
  以同样的编译选项构建并实跑，结果见 §10.9。
- 容量：片上 URAM 后端约 16.6 MiB（463 个 tile），bring-up 的三个 aperture 用掉
  11 MiB。四项测试实测 arena 末端为 vecadd `0x203000`、reduction `0x200440`、
  shared_memory `0x200800`、naive_gemm `0x200c00`，8 MiB 的 AP0 足够。

## 8. 未完成与阻碍

| 阻碍 | 影响 |
|------|------|
| **板级烧写需要负责人授权** | 已按用户指令完成：烧写走 `aved_flash.sh`（partition 0 + `device_boot` 热重编程，不重启主机），回滚源是 partition 1，见 §10.5 |
| XRT 未安装（无 `xbutil`/`xbmgmt`/`/dev/xocl*`） | 经典 XRT 流程不可用；真实板卡只能走 AMI/flash + QDMA 字符设备 + `/dev/mem` MMIO |
| FPGA 服务器 Docker 不可用 | 可复现性只能靠 plain Vivado + 固定配置文件 |
| `scripts/build_fpga.sh --platform aved` 仍然明确失败 | 这是有意保留的：`v80_gpu_aved.tcl` 只描述形状；真正的 AVED 构建入口是 `fpga/xilinx/scripts/aved_build.sh`，见 §10.2 |
| `uram` 配置的主机数据通路只有 60 KiB host window | 该配置没有 PCIe，这一点无法在片上解决；AVED 配置改用 QDMA 字符设备 DMA（`GPGPU_BACKEND_QDMA`），见 §10.4。`fpga/xilinx/plan/host_driver_plan.md` 描述的 QDMA 通路现已实现 |
| 片上 URAM 容量 16.6 MiB | arena 放不下时只能用缩小的问题规模，而缩小规模的通过不能推广到默认规模；默认规模要用 DDR 后端 |
| Kernel Execution Time / Memory Bandwidth / Host-Device Transfer Time | 已在实体板卡上测得，见 §10.9；口径与限制见该节 |

## 9. 复现

```bash
# 仓库传到 FPGA 服务器（不要用 scp 推 .sv/.sh：本地 autocrlf 会带 CRLF）
cd /tmp/gpgpu-p9 && git fetch -q origin wip/phase4-fpu && git reset -q --hard origin/wip/phase4-fpu
git archive --format=tar HEAD rtl fpga scripts configs tools benchmarks docs spec > /tmp/p9.tar

# 构建（不烧写）
bash scripts/build_fpga.sh --config minimal --platform uram --stage all --jobs 24

# 产物
fpga/xilinx/build/gpu_uram_minimal/fpga_metrics_synth.txt
fpga/xilinx/build/gpu_uram_minimal/fpga_metrics_impl.txt
fpga/xilinx/build/gpu_uram_minimal/logs/{utilization,timing_summary,drc,clock_utilization}_*.rpt
fpga/xilinx/build/gpu_uram_minimal/*.pdi

# 存储包装等价性回归（在有 third_party 与 CUDA 工具链的机器上）
FPGA_MEM=1 bash tests/bench/run_bench.sh level1/vecadd minimal
```

## 10. AVED 路线：把 GPU 部署到实体板卡

§1–§9 描述的是 `uram` bring-up 配置：片上 URAM 设备内存 + 片上主机替身，没有
PCIe。它能综合、能布局布线、能出 device image，但**不可能上板**：没有主机通路，
板卡上没有任何东西能读写它的寄存器或设备内存。

规范 §11 要求的是实体板卡验证，因此本轮增加了一条把同一份 GPU RTL 装进
AMD AVED 外壳的路线。

### 10.1 为什么用 AVED 外壳

| 事实 | 后果 |
|------|------|
| 本机没有 XRT（无 `xbutil`/`xbmgmt`/`/dev/xocl*`） | 经典 xclbin 流程不可用 |
| 本机有 AMI 2.3.0 与 `qdma_pf` 驱动 | `ami_tool` 烧写 + QDMA 字符设备是唯一可用通路 |
| QDMA PF 挂在 `0000:15:00.1`，BAR4 权限 `0666` | 主机访问寄存器与 DMA **不需要 root**（只有烧写需要） |
| AMI 2.3.0 支持 `device_boot` | 热重编程，**不需要重启主机** |
| AVED 源码在位（`$HOME/V80_design/AVED-amd_v80_gen5x8_24.1_20241002`） | 可以直接 source 它的 block design |

AVED 源码**没有复制进本仓库**：`fpga/xilinx/scripts/aved_build.sh` 在构建时从
`GPGPU_AVED_ROOT` 读取，只有 `pdi_combine.bif` 与 `fpt_pdi_gen.py` 因 bootgen 与
FPT 生成脚本要求固定相对路径而拷进工作目录。使用情况记在 `IP_PROVENANCE.md` 与
`THIRD_PARTY_NOTICES.md`。

### 10.2 集成方式

`fpga/xilinx/scripts/aved_create_design.tcl` source AVED 的
`hw/amd_v80_gen5x8_24.1/src/bd/create_bd_design.tcl` 并 `create_root_design ""`，然后
原地改造：

1. 删除 HLS 应用核 `mha_concurrent_kernel_0` 及其 SmartConnect；
2. 把 `clock_reset/usr_clk_wiz` 的 `CLKOUT_REQUESTED_OUT_FREQUENCY` 改成
   `"$GPU_MHZ,500"`（**必须是逗号分隔字符串**，`[list 20 500]` 会让 clk_wizard
   报 `missing operand at _@_` 并静默恢复成 100 MHz）；
3. 新建 module reference `gpgpu_gpu_0`（`fpga/xilinx/rtl/gpgpu_aved_kernel.v`，
   Verilog-2001；Vivado 拒绝 SystemVerilog 作为 module reference 顶层，
   `filemgmt 56-195`）；
4. 控制面：`axi_noc_cips/M01_AXI` → `gpgpu_ctrl_smc` → `gpgpu_gpu_0/S_AXI`；
5. 数据面：`gpgpu_gpu_0/M_AXI` → `gpgpu_mem_smc` → `axi_noc_cips/HBM00_AXI`；
6. 地址分配；
7. 两遍 `validate_bd_design`：第一遍**预期**报 `BD 41-237`（FREQ_HZ 不匹配），
   它的作用是让 SmartConnect 从 `clk_usr_0` 推导出真实频率（20 MHz 请求下是
   19999799 Hz），第二遍之前把该值拷到 GPU 的两个接口上，第二遍必须干净。
   在第一遍之前拷贝会拷到尚未推导的 100 MHz 默认值，等于没做。

GPU 时钟取 **20 MHz**：bring-up 构建在 100 MHz 下 impl WNS −30.052 ns、可达
24.968 MHz（§6.6）。`clk_usr_0` 同时驱动 NoC 的 `aclk5` 组（HBM 端口与 `M01_AXI`），
所以整组同频，**不插入跨时钟域**——这是刻意的简化，代价是 HBM 带宽低。

### 10.3 地址映射（BD 导出实测，不是推导）

`aved_create_design.tcl` 在校验通过后把 `get_bd_addr_segs -hierarchical` 的
OFFSET/RANGE 写到 `$WORK/address_segments.tsv`。实测：

| 段 | 地址 | 范围 |
|----|------|------|
| `cips/CPM_PCIE_NOC_0` → `HBM0_PC0` | `0x0000004000000000` | 1 GiB |
| `cips/CPM_PCIE_NOC_0` → `gpgpu_gpu_0/reg0` | `0x0000020200000000` | 64 KiB |
| `axi_noc_cips/HBM00_AXI/HBM0_PC0`（PL 侧固定） | `0x40_0000_0000` | 1 GiB |

由此得到两个结论：

- 主机侧 QDMA 的 DMA 基址是 **`0x4000000000`**，与同板 h3 项目实测一致；
- 寄存器块在 BAR4 偏移 **0**（`0x202_0000_0000` 是 AVED 给应用核留的
  `CPM_PCIE_NOC_0` 偏移），主机 `mmap` `resource4` 的前 64 KiB 即寄存器块。

GPU 侧不能从 0 寻址 HBM：NoC 要求 PL 侧 `HBM0_PC0` 的基址固定为 `0x40_0000_0000`，
指定其它 offset 会报 `BD 41-1075`。因此 `gpgpu_aved_kernel.v` 用 `AXI_BASE` 参数
在两个地址输出上加 `0x4000000000`，**GPU 内部的 aperture 算术与寄存器映射不变**。

### 10.4 主机侧：qdma 后端

AVED 构建把 `gpgpu_fpga_top` 的 `MEM_BACKEND_AXI` 固定为 1，这个配置下
`h_req_ready` 与 `h_rsp_valid` 恒为 0，**60 KiB host window 不可用**。所以
`fpga/xilinx/host/` 新增 `GPGPU_BACKEND_QDMA`：

- 寄存器：`open("/sys/bus/pci/devices/0000:15:00.1/resource4", O_RDWR|O_SYNC)` +
  `mmap`（权限 `0666`，不需要 root）；
- 设备内存：`open("/dev/qdma15001-MM-0", O_RDWR)`，`lseek()` 携带 AXI 地址，
  `write()` 是 H2C、`read()` 是 C2H，默认 1 MiB 一段；
- `gpgpu_fpga_h2c/c2h` 的签名与 aperture 变换不变，只换传输层；QDMA 路径同样按
  aperture 预算做范围检查（窗口路径原本由 `win_place()` 负责）。

新增 `fpga/xilinx/host/gpgpu_board_probe.c`（寄存器自检、两个独立偏移的
pattern 读写回、传输带宽）与 `fpga/xilinx/host/board_run.sh`（探针 + 四项板级测试
+ 指标汇总）。`gpgpu_board_test.c` 增加 `--backend qdma`、`--bar-res`、`--dma-dev`、
`--dma-base`、`--dma-chunk`、`--clock-mhz`，并输出 host→device / device→host 的
字节数与毫秒、launch→完成 的墙钟时间、`mcycle`/`minstret` 与全部 PMU 计数器。

### 10.5 烧写与回滚

本卡是共享的，现役镜像的 logic UUID 已记录在维护环境中，
不属于本仓库任何工程，也没有对应的 PDI 可作回滚源。因此回滚靠**另一个 flash
分区**：`fpga/xilinx/scripts/aved_flash.sh` 默认烧 **partition 0**，而此前同板
工作烧的是 partition 1，于是 partition 1 保持原样，回滚就是
`ami_tool device_boot -p 1` 加一次总线 rescan。

流程：`cfgmem_info` 记录 FPT → `cfgmem_program -p 0` → 写 1 到
`/sys/bus/pci/devices/0000:15:00.1/remove` → `device_boot -p 0` → 轮询
`ami_tool overview` 直到 `READY` → 校验 PF1 重新枚举且驱动是 `qdma-pf`。
**全程不重启主机**，因此不会打断这台机器上其他用户的长期会话。


**热重编程后必须手工恢复 PF1 的 BAR/Command。** 实测 `echo 1 > remove` 加
`/sys/bus/pci/rescan`、以及 `ami_tool reload -t pci -d 15:00.0` 都无效，只有
`setpci` 写得住：

```bash
sudo setpci -s 15:00.1 BASE_ADDRESS_1=0x00002200
sudo setpci -s 15:00.1 BASE_ADDRESS_0=0x10000000   # 内核分配的是 0x220010000000
sudo setpci -s 15:00.1 BASE_ADDRESS_3=0x00000000
sudo setpci -s 15:00.1 BASE_ADDRESS_2=0x92000004
sudo setpci -s 15:00.1 BASE_ADDRESS_5=0x00000000
sudo setpci -s 15:00.1 BASE_ADDRESS_4=0x92400004
sudo setpci -s 15:00.1 COMMAND=0x0006
```

回读期望 `COMMAND=0006`、`BASE_ADDRESS_0=1000000c`、`BASE_ADDRESS_1=00002200`、
`BASE_ADDRESS_2=92000004`、`BASE_ADDRESS_4=92400004`。之后重载驱动并恢复队列：

```bash
sudo modprobe -r qdma_pf; sleep 4; sudo modprobe qdma_pf; sleep 12
sudo systemctl restart v80-qdma-init.service       # 把 qmax 写回 4096
sudo dma-ctl qdma15001 q add idx 0 mode mm dir bi  # 生成 /dev/qdma15001-MM-0
sudo dma-ctl qdma15001 q start idx 0 dir bi mm_chn 0
```

`v80-qdma-init.service`（`/usr/local/sbin/v80-qdma-init`）是开机时把 `qmax` 写成
4096 的服务；它只做这一件事，不建队列、不传数据、不改 PCI 配置。模块重载后
`qmax` 回到 0，队列为空，字符设备不生成，必须重跑它。

### 10.6 板级运行

```bash
# 构建（不烧写）；10 MHz 是上板候选
bash fpga/xilinx/scripts/aved_build.sh --gpu-mhz 10 --jobs 12 \
     --work fpga/xilinx/build/aved_gpu_minimal_10mhz

# 烧写 partition 0 并热重编程
bash fpga/xilinx/scripts/aved_flash.sh \
     --pdi fpga/xilinx/build/aved_gpu_minimal_10mhz/gpgpu_aved_gpu.pdi

# 恢复 PF1 的 BAR/Command 与 QDMA 队列，见 §10.5

# 主机侧
cd fpga/xilinx/host && make qdma
bash board_run.sh --artefacts "$HOME/gpgpu-board-runs/p9art" \
     --out "$HOME/gpgpu-board-runs/p9out_run2" --clock-mhz 10
```

四项板级测试的 artefact 用真实 kernel 二进制准备（`golden.py --elf --vxbin`），
不是 selftest 用的合成布局；CPU golden 由 `benchmarks/*/bench.py` 给出。

### 10.7 上板前的 AXI4 后端功能验证

`gpgpu_mem_to_axi4` 与 `gpgpu_fpga_csr` 在本轮之前**没有任何功能覆盖**：
`sim/verilator/tb/gpu_tb.sv` 直接驱动 `gpu_top` 并对着行为级内存数组取指/访存，
完全不经过 AXI4-Lite 寄存器块和 AXI4 主桥。而 AVED 构建把 `MEM_BACKEND_AXI`
固定为 1，这正是要烧进板卡的配置。若桥有 bug，只能在烧写后才发现，代价是
2–4 小时的 AVED 重建加一次重新烧写。

因此新增：

- `fpga/xilinx/sim/tb/gpgpu_fpga_axi_tb.sv`：实例化 `gpgpu_fpga_top`
  （`MEM_BACKEND_AXI=1`），前面挂一个 AXI4-Lite 主机模型（寄存器序列与
  `fpga/xilinx/host/gpgpu_fpga_host.c` 完全一致），后面挂一个 AXI4 从机内存模型
  （单拍 INCR、`AWSIZE=ARSIZE=5`、32 B）。
- `fpga/xilinx/sim/run_axi_sim.sh`：构建并运行它，`FPGA_MEM=1` 时片上存储换成
  `rtl/technology/fpga` 的推断映射（即烧写位流用的那套）。

用四项真实 kernel artefact（`golden.py --elf --vxbin` 产出，非合成布局）跑通：

| 测试 | 后端 | 周期 | minstret | cta_done | 与 CPU golden |
|------|------|------|----------|----------|---------------|
| vecadd | 行为级（`gpu_tb`） | 192424 | 2434 | 1 | 1024/1024 一致 |
| vecadd | AXI4（本 TB） | 227443 | 2434 | 1 | 1024/1024 一致 |
| reduction | 行为级 | 251500 | 4625 | 1 | 16/16 一致 |
| reduction | AXI4 | 296858 | 4625 | 1 | 16/16 一致 |
| shared_memory | 行为级 | 168962 | 1853 | 1 | 256/256 一致 |
| shared_memory | AXI4 | 208908 | 1853 | 1 | 256/256 一致 |
| naive_gemm | 行为级 | 143363 | 2844 | 1 | 256/256 一致 |
| naive_gemm | AXI4 | 171288 | 2844 | 1 | 256/256 一致 |

两种后端的 dump **逐字节相同**（`cmp` 通过），`mem_errors=0`、`halted=0`、
`err_code=0`；寄存器自检 `MAGIC=0x47505531`、`VERSION=0x00010000`、
`CAPS0=0x04200401`、`CAPS1=0x00001020` 全部符合 `gpgpu_fpga_csr` 的定义。

AXI4 路径周期数比行为级高 18–24%，这是预期的：`gpgpu_mem_to_axi4` 每次只放
一个事务在飞（无重排序缓冲），而行为级数组是零延迟的。这只是仿真相对延迟，
**不是**板上的执行时间。

上表用的是通用行为级存储包装（`rtl/technology/generic`）。用 `FPGA_MEM=1` 重跑
——即 `rtl/technology/fpga` 的 BRAM/LUTRAM 推断映射，也就是烧写位流实际使用的那套
——四项同样全部与 CPU golden 一致，周期数与 dump 都和通用映射**完全相同**。

`launch.json` 里的 `hw_grid` 是 `[num_cores, 1, 1]`，即 minimal 配置下只发 1 个
CTA，而 `cuda_grid` 是 `(32,1,1)`。这不是缺陷：四项 kernel 都用 grid-stride 循环，
1 个 CTA（32 线程）就能算完全部元素；把 `GRID_X` 改成 32 结果不变，只是 32 倍
冗余计算，4M 周期预算内跑不完（实测 `cta_done=20/32` 超时）。因此 golden 与
artefact 都以 `hw_grid` 为准。

> 排查记录：`launch.args` 原本只带 `+SPARSE_IMAGE=`，不带 `+IMAGE=`。输入数组
> （kargs 与 a/b/c）在平坦的 `image.hex` 里，不在稀疏映像里，所以最初四项测试
> 虽然都 `TB_PASS`，结果窗口却是全零——kernel 读到的是未初始化的输入。现在
> `tools/host/gpgpu_host.py` 与 `fpga/xilinx/host/golden.py` 都会把
> `+IMAGE=<outdir>/image.hex` 写进 `launch.args`，artefact 自带完整启动契约。
> 板级路径不受影响：`gpgpu_board_test.c` 本来就直接读 `image.hex`。

### 10.8 AVED 外壳内的综合实测资源

下面是 GPU 模块 **OOC 综合阶段**的数字（`top_gpgpu_gpu_0_0_synth_1`，`minimal`
配置，`MEM_BACKEND_AXI=1`，Vivado 2024.1）。10 MHz 构建的 `impl_1` 已完成，
布局布线后的整设计数字见本节末尾：

| 资源 | Used | Available | Util% |
|------|------|-----------|-------|
| Register as Flip Flop | 42511 | 5148416 | 0.83 |
| Register as Latch | 0 | 5148416 | 0.00 |
| CLB LUTs | 231333 | 2574208 | 8.99 |
| LUT as Logic | 231153 | 2574208 | 8.98 |
| LUT as Memory（分布式 RAM） | 180 | 1287104 | 0.01 |
| LUT as Shift Register | 0 | — | 0 |
| LOOKAHEAD8 | 4651 | 321776 | 1.45 |
| Block RAM Tile | 332 | 3741 | 8.87 |
| RAMB36E5 / RAMB18E5 | 328 / 8 | 3741 / 7482 | — |
| URAM | 0 | 1925 | 0.00 |
| DSP Slices（全部 DSP58） | 57 | 10848 | 0.53 |

两点值得单独记下：

- **锁存器为 0。** 规范的可综合性要求禁止锁存器，此前只在 Verilator lint 上
  验证过；这是第一次由实际 FPGA 工具在真实综合结果上确认。
- **URAM 为 0。** 这是 `MEM_BACKEND_AXI=1` 的必然结果：设备内存在 HBM/DDR 里，
  经 AXI4 访问，不占片上 URAM。片上存储只有寄存器堆、共享内存、L1/L2 与
  ICache，全部落在 332 个 BRAM tile 加 180 个分布式 RAM LUT 上。

`top_wrapper` 顶层的 `synth_1` 报告只有 12132 个 CLB LUT、0 个 BRAM，因为 OOC
综合过的 IP 在顶层是黑盒，不计入顶层报告。整设计的权威资源数取自 10 MHz 构建
`impl_1` 的 `extract_metrics`：`luts=238006 ff=53685 bram=332 uram=0 dsp=57
wns=0.870 tns=0.000 fmax=109.529`。其中 `fmax` 是 `extract_metrics` 报告的
第一个时钟，不一定是 GPU 域；GPU 域是 10 MHz（两条 AXI 路径的 `FREQ_SYNC_OK`
读数均为 `9999899`）。布线后时序摘要为 `WNS=0.870 / TNS=0.000 / WHS=0.010 /
THS=0.000`，PDI 为 `19,095,696` B。

### 10.9 板级结果

本节全部数字来自**实体板卡**（Alveo V80，`15:00.0`）。镜像为 10 MHz AVED 构建
（PDI `19,095,696` B，sha256 `41fd02e622e7e2e7879bb55fd6c536a8aa597dd076a655ea2947f495c502c7dc`），
烧入 partition 0 后 `device_boot` 热重编程，logic UUID 由 `7cd605f4…` 变为
`d890003e07798b55fa134ec46b81c891`。主机侧为 `fpga/xilinx/host/build/qdma/`，
仓库提交 `be84d0e`，运行目录 `p9out_run2`。

**probe**（`gpgpu_board_probe --backend qdma --dma-base 0x4000000000`）

| 项 | 实测 |
|----|------|
| 寄存器 | `MAGIC=0x47505531`、`VERSION=0x00010000`、`CAPS0=0x04200401`（1 core / 4 warps / 32 threads / 4 lanes）、`CAPS1=0x00001020`（32 B/beat、16 个 PMU 事件）；scratch 读写 PASS |
| aperture | AP0 `0x0..0x800000`、AP1 `0x180000000..0x180100000`、AP2 `0xffd80000..0xfff80000`；物理设备内存 11,534,336 B |
| DMA 正确性 | 1 MiB @ `0x1000` 写回一致；1 MiB @ `0x101000` 写回一致；写完 B 之后重读 A，A 仍保持自己的图案（两个窗口不重叠，独立性是实测的） |
| DMA 带宽 | host→device 1 MiB / 0.678 ms = 1475.01 MiB/s；device→host 1 MiB / 0.420 ms = 2380.44 MiB/s |
| 结论 | `RESULT: PROBE-PASS` |

**四项 CUDA benchmark**（`board_run.sh --clock-mhz 10`）

| benchmark | 结果窗口 | kernel cycles | 内核时间 | wall clock | 设备内存流量 | 设备内存带宽 | host→device | device→host |
|-----------|----------|---------------|----------|------------|--------------|--------------|--------------|--------------|
| vecadd | 1024/1024 一致 | 371567 | 37.157 ms | 36.942 ms | 441,824 B | 11.34 MiB/s | 2,127,152 B / 21.916 ms | 4,100 B / 0.456 ms |
| reduction | 16/16 一致 | 503569 | 50.357 ms | 50.155 ms | 595,808 B | 11.28 MiB/s | 2,115,944 B / 23.662 ms | 68 B / 0.483 ms |
| shared_memory | 256/256 一致 | 389214 | 38.921 ms | 38.721 ms | 523,040 B | 12.82 MiB/s | 2,116,904 B / 21.974 ms | 1,028 B / 0.458 ms |
| naive_gemm | 256/256 一致 | 294342 | 29.434 ms | 29.234 ms | 352,480 B | 11.42 MiB/s | 2,117,936 B / 19.326 ms | 1,028 B / 0.541 ms |

四项全部 `RESULT: PASS`，`probe rc=0`，`board_run.sh` 退出码 0。每项的
`err_code=0`、`mem_err_cnt=0`、`halted=0`、`cta_done=1`，退出邮箱读回
`0x00000000`；vecadd 装载 3100 个平坦镜像字与 3120 个稀疏映像字，装载后镜像
触达的物理偏移为 `0xb00000`（11,534,336 B，即全部设备内存）。

三项规范要求指标的口径：

- **Kernel Execution Time** = PMU event 0（`cycles`）/ 10 MHz。PMU 计数器在每次
  launch 前由 `CTRL.pmu_clear` 清零（`gpgpu_board_test.c`），所以这是本次内核的
  周期数。`mcycle` 不能用：它在 `rtl/core/gpu_core.sv` 里只在复位时清零，实测
  四次读数单调递增（15071262687 → 15072079959 → 15072763880 → 15073318037），
  是自上电起累计。
- **Memory Bandwidth** =（PMU `mem_read` + `mem_write`）× 32 B / 内核时间。
  11–13 MiB/s 是 10 MHz 时钟加单事务在飞（`gpgpu_mem_to_axi4` 无重排序缓冲）下
  的实测值，不是器件或 HBM 的极限。
- **Host-Device Transfer Time** 为上表 h2c / c2h 两列。h2c 约 2.03 MiB / 20 ms
  （85–105 MiB/s）明显低于 probe 的单次 1 MiB（1475 MiB/s）：装载按
  `RUN_WORDS = 4096`（16 KiB）一段提交，约 130 次传输，固定开销主导。这一点
  没有优化。

**与仿真的交叉核对。** `minstret` 在板上同样自复位累计，四次读数的增量
（2434 / 4625 / 1853 / 2844）与 §10.7 AXI4 仿真的 `minstret` **逐个相等**；
两次 `board_run` 之间 `mcycle` 前进 2,129,540,834 周期，与约 213 s 的间隔相符。
GPU 域 10 MHz 由两条独立证据确认：BD 的 `FREQ_SYNC_OK` 读数 `9999899`，以及
PMU 周期数 / wall clock ≈ 10.06 MHz。

**范围与限制（不要外推）**：

- 四项 kernel 都只发 1 个 CTA（`hw_grid = [1,1,1]`，32 线程），与 §10.7 相同；
  `cuda_grid = (32,1,1)` 没有以 32 个 CTA 的形式在板上跑过。
- 10 MHz 是 bring-up 时钟，29–50 ms 的内核时间不是性能结论。
- 只有 `minimal` 配置（1 core / 4 warps / 4 lanes）上板。
- 没有做门级仿真、DRC 或 LVS；Phase 8 的 ASIC 侧同样未完成。

### 10.10 本轮板级部署中发生的问题（如实记录）

1. **误启动全量重跑，删掉了 10 MHz 已收敛的产物。** 补跑时漏传 `--post-only`，
   `aved_build.sh` 因此从头重跑，`aved_create_design.tcl` 重建工程时删掉了
   `build/prj.runs/impl_1/`，已收敛的 `top_wrapper_routed.dcp`（178,819,358 B）
   与 `top_wrapper.pdi`（18,237,232 B）丢失。约 4 分钟后发现并停掉（只按
   10 MHz 路径匹配，20 MHz 构建未受影响）。被删那次构建的完整日志留档在
   `/tmp/p9_10mhz_first_run_vivado.log`（1,043,328 B），其中的 `AVED_GPU_BUILD_OK`
   与布线后 `WNS=0.870 / TNS=0.000 / WHS=0.010 / THS=0.000` **属于被删掉的那次
   构建**；本报告引用的是重跑（01:18 起，`aved_build_post.sh`，sha256
   `25d16d2c…`，与 origin 的 `aved_build.sh` 逐字节相同）的结果。
2. **热重编程后内核不会重写 PF1 的 BAR/Command**，只有手工 `setpci` 写得住，
   见 §10.5。这是烧写流程的实质缺陷。我第一次把 `BASE_ADDRESS_0` 写成
   `0x00000000`，而内核分配的是 `0x2200_1000_0000`（低 32 位应为 `0x10000000`），
   驱动因此报 `qdma_is_config_bar: Invalid config bar, err:-4` → `probe of
   0000:15:00.1 failed with error -22`；改正后 probe 成功。
3. **重载 `qdma_pf` 会丢掉开机配好的队列容量**：`qmax` 回到 0、队列为空、
   `/dev/qdma15001-MM-0` 不生成。恢复方式见 §10.5。
4. **probe 的 DMA 独立性测试本身是错的**（`f8f9db2`）。原来在 `0x1000` 与
   `0x2000` 各写 1 MiB，两个窗口从 `0x2000` 起重叠，A 读回的是 B 的图案（板上
   实测：word 1024 读 `0x33333333`，写的是 `0xeef7d511`），而程序随后打印
   「两个偏移互相独立」。现在 B 紧接 A 之后，并在写完 B 之后再读回 A。
5. **RTL 的 AP1 复位默认值错了**（`f8f9db2`）。`gpgpu_fpga_csr.sv` 复位为
   `0x1800000000`，而工具链把 kernel 链在 `0x180000000`（`scripts/gpgpu-cc` 的
   `STARTUP_ADDR`，以及每个 `program.sparse` 的第一行）。板上实测 probe 读到
   `0x1800000000..0x1800100000`。AXI 仿真 testbench 与主机板级测试都在使用前
   编程基址，所以这个错误在仿真里从未暴露。**烧进板卡的镜像仍是旧默认值**；
   板级测试每次都会编程成 `0x180000000`（`gpgpu_board_test.c` 的
   `gpgpu_fpga_set_aperture_bases`），因此实跑不受影响。probe 打印的是当前寄存器
   值，所以第二次运行的 probe 读到的是已被编程的正确值。
6. **板级度量最初用错了计数器**（`be84d0e`）。用 `mcycle` 推内核时间得到
   1,294,041 ms（wall clock 只有 50 ms），带宽因此算成 0.00 MiB/s；device→host
   在结果读回之前就打印，永远是 0 字节。已改为 PMU event 0，并在全部传输完成后
   打印；上表是修正后的数字。
7. **20 MHz 构建不作上板候选**：布线后 WNS −13.104 ns，不收敛。
