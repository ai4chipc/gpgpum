# Project: Independent CUDA-Compatible GPGPU — From RTL to FPGA and ASIC

## 1. 项目目标

你是一名资深 GPU 体系结构、数字集成电路、LLVM 编译器、FPGA 和 ASIC 物理设计专家。

请独立设计并实现一套具有原创微架构和原创 SystemVerilog RTL 的 CUDA-compatible RISC-V GPGPU。

上层采用 CuPBoP-Vortex 兼容软件路线，底层独立设计硬件，不直接复制 Vortex 或其他开源 GPU RTL。

最终实现完整技术链路：

```text
CUDA C++ Application
         |
CuPBoP + LLVM Compiler
         |
RISC-V GPU ISA / ABI
         |
Compatible Runtime / Driver
         |
Original GPGPU SystemVerilog RTL
         |
         +--- Verilator RTL Simulation
         |
         +--- FPGA Synthesis and Hardware Verification
         |
         +--- Yosys + OpenROAD ASIC Implementation
                      |
                    GDSII
```

最终交付的是一套完整的 GPU 软硬件工程，而不是架构设计文档、行为级模拟器、第三方 GPU Fork 或仅能运行少量算子的专用加速器。

## 2. 知识产权与原创性要求

本项目采用 Vortex-compatible 而非 Vortex-based 技术路线。

所有核心 GPU RTL 必须独立设计。

禁止：

- 直接复制 Vortex 或其他开源 GPU RTL。
- 通过改名、格式转换、模块拆分、代码重构掩盖第三方代码来源。
- 删除第三方版权声明。
- 将第三方 RTL、编译器、Runtime 或硬件 IP 宣称为自主研发成果。
- 使用来源不明的代码。
- 未经项目所有者授权公开项目源码。

允许参考公开论文、ISA 规范、标准协议、公开 API 和功能测试规范。

采用 Clean-room Development 思路：

- Specification Agent：分析公开 ISA、ABI、CUDA 语义和软件接口，形成独立功能规范。
- Hardware Agent：依据规范独立完成微架构和 RTL，不接触第三方 GPU RTL。
- Verification Agent：执行功能验证、差分测试、代码来源及许可证审计。

如果无法真正隔离 Agent 的上下文、文件和权限，不得声称完成严格的洁净室开发。

允许依据对应许可证合法复用：

- CuPBoP。
- CuPBoP-Vortex 软件部分。
- LLVM / Clang。
- RISC-V Toolchain。
- Verilator。
- Yosys。
- OpenROAD。
- FPGA 厂商提供的 IP。
- 合法获得的 PDK、Standard Cell 和 SRAM Macro。

第三方依赖必须独立管理，保留 LICENSE、NOTICE、版权声明、版本、修改记录及依赖信息。

建立：

```text
IP_PROVENANCE.md
ORIGINALITY_REPORT.md
THIRD_PARTY_NOTICES.md
SBOM.spdx.json
licenses/
```

不得将合法复用的第三方代码计入原创成果。

原创性审计不等于专利审查，也不得伪造版权归属或法律结论。

## 3. 软件工具链

参考以下公开项目：

- https://github.com/cupbop/CuPBoP
- https://github.com/cupbop/CuPBoP_Vortex
- https://github.com/vortexgpgpu/vortex
- https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts

首先确定可复现的软件版本组合，锁定全部 Git Commit 和关键依赖。

分析 CuPBoP-Vortex 编译器实际生成的：

- RISC-V GPU Instruction。
- SIMT ISA Extension。
- CSR。
- Kernel Argument Layout。
- Binary Format。
- Thread Indexing。
- Memory Address Space。
- Barrier Semantics。
- Warp-level Operation。
- Runtime ABI。

基于公开规范独立实现兼容硬件。

支持 CUDA Host Code 和 Device Kernel 的分离编译，包括：

- Clang CUDA Frontend。
- LLVM / NVVM IR。
- CuPBoP Host Translation。
- CuPBoP Kernel Translation。
- RISC-V Backend。
- Device Binary Generation。
- Runtime Linking。

实现 CUDA Runtime 兼容接口：

```cpp
cudaMalloc()
cudaFree()
cudaMemcpy()
cudaMemset()
cudaDeviceSynchronize()
cudaGetDeviceProperties()
cudaGetLastError()
cudaGetErrorString()
```

支持：

```cpp
kernel<<<grid, block>>>(args);
```

逐步扩展 Stream、Event、异步执行和多 Kernel 调度。

不允许依赖 NVIDIA GPU 执行目标 CUDA Kernel。

合法使用 CUDA Headers 和开发依赖时，应审查相关许可及分发条件。

提供统一接口：

```bash
gpgpu-cc vecadd.cu -o vecadd

gpgpu-run --backend=sim ./vecadd
gpgpu-run --backend=rtlsim ./vecadd
gpgpu-run --backend=fpga ./vecadd
```

相同 ISA 和硬件配置下，应尽可能保证不同执行后端使用同一 GPU Kernel Binary。

## 4. 自主 GPGPU 微架构

采用参数化 RISC-V SIMT 架构。

独立设计以下模块：

- GPU Command Processor。
- Compute Cluster。
- SIMT Core。
- Warp Scheduler。
- Thread State Manager。
- Instruction Fetch and Decode。
- Instruction Dispatch。
- Scoreboard。
- Operand Collector。
- Register File。
- Integer ALU。
- Floating-Point Unit。
- Load/Store Unit。
- Branch Divergence and Reconvergence。
- Barrier Unit。
- Atomic Memory Unit。
- Memory Coalescer。
- Shared Memory。
- L1/L2 Cache。
- On-chip Interconnect。
- Performance Monitoring Unit。

支持多 Warp 驻留、多 Core 并行执行、指令相关处理、访存反压和流水线 Stall。

每个核心模块均需提供功能规范、微架构设计、数据通路、控制逻辑、设计选择理由及独立 RTL 实现。

不能直接使用第三方 GPU 的内部模块结构作为代码实现模板。

## 5. ISA 与 CUDA 语义

优先采用 RV64，根据锁定工具链的真实输出确定具体 ISA Extension。

实现：

- 整数和浮点运算。
- 整数乘除法。
- Load/Store。
- Branch/Jump。
- CSR。
- Atomic Memory Operation。
- Thread Mask Control。
- Warp Spawn。
- Branch Divergence。
- Reconvergence。
- Barrier。

支持 CUDA 语义：

```cpp
threadIdx
blockIdx
blockDim
gridDim
__global__
__device__
__shared__
__syncthreads()
atomicAdd()
atomicCAS()
__shfl_sync()
__ballot_sync()
__activemask()
```

初期采用32线程逻辑 Warp。

允许物理执行 Lane 数量小于逻辑 Warp 宽度，但必须实现正确的多周期执行和 Warp-level Operation。

不得通过静默改变 CUDA 程序语义解决硬件资源不足问题。

对于尚不支持的特性，提供明确的编译或运行时错误。

## 6. FPGA / ASIC 统一 RTL 设计

从第一天开始按照 ASIC 可综合标准编写 RTL，而不是在 FPGA 实现完成后再进行大规模移植。

核心 GPU RTL 必须同时支持：

- Verilator 仿真。
- FPGA 综合。
- Yosys ASIC 逻辑综合。
- OpenROAD 物理实现。

禁止在可综合硬件路径中使用：

- 不可综合的动态数据结构。
- 不可综合的延时语句。
- 仿真专用系统函数。
- 依赖 initial 初始化的架构状态。
- 不可综合的递归。
- DPI-C 执行核心硬件功能。
- 未受控的组合反馈环。
- 无明确设计依据的多时钟域。
- FPGA 专用 Primitive 与核心计算逻辑直接耦合。

允许在 Testbench 中使用仿真专用功能。

设计统一的技术抽象层：

```text
rtl/
├── common/
├── core/
├── execution/
├── memory/
├── interconnect/
├── control/
├── top/
└── technology/
    ├── generic/
    ├── fpga/
    └── asic/
```

Generic、FPGA 和 ASIC 共享 GPU 核心计算逻辑，仅在存储器、时钟、复位、IO 和工艺相关单元上进行必要替换。

## 7. ASIC Memory Architecture

GPU 的 Register File、Shared Memory 和 Cache 是 ASIC 面积及功耗的重要组成部分，必须从微架构设计阶段考虑物理实现。

建立统一 Memory Wrapper：

```text
gpu_sram_1rw
gpu_sram_1r1w
gpu_sram_2rw
gpu_regfile
gpu_cache_data
gpu_cache_tag
```

每类存储器支持：

- RTL 行为模型。
- FPGA BRAM / URAM 实现。
- ASIC SRAM Macro 实现。
- 小规模 Standard Cell 实现。

必须统一读写延迟、端口冲突行为、字节写掩码及 Read-during-write 语义。

重点研究 Register File 的多端口实现：

- Memory Banking。
- Operand Collection。
- Register File Replication。
- Time-multiplexed Read/Write。
- SRAM-based Register File。
- Warp-aware Banking。

不得无条件将大规模 Register File、Shared Memory 和 Cache 全部综合成触发器。

对于 ASIC SRAM Macro，需要提供或依法获取：

```text
memory.lib
memory.lef
memory.gds
memory.v
```

根据需要补充 LVS/CDL 和其他物理验证模型。

优先使用对应工艺平台可用的真实或经过说明的 SRAM Macro。

允许使用 FakeRAM 进行早期 PPA 探索，但必须明确其模型性质。

不得：

- 使用零面积 Blackbox 隐藏存储开销。
- 将 FakeRAM 的结果冒充真实 SRAM 流片结果。
- 在最终 PPA 统计中遗漏 SRAM Macro。
- 使用不可物理实现的多端口 SRAM 假设。
- 通过删除存储容量获得虚假的面积优势。

当目标工艺没有适配的真实 SRAM Macro 时，应报告逻辑实现版本和估算版本，并说明局限。

## 8. 参数化硬件配置

建立统一配置文件生成：

- RTL Configuration。
- Compiler Configuration。
- Runtime Configuration。
- FPGA Configuration。
- ASIC Configuration。

支持：

```text
XLEN
NUM_CLUSTERS
NUM_CORES
NUM_WARPS
THREADS_PER_WARP
PHYSICAL_EXECUTION_LANES
NUM_ALU_LANES
NUM_FPU_LANES
REGISTER_FILE_SIZE
SHARED_MEMORY_SIZE
L1_CACHE_SIZE
L2_CACHE_SIZE
MEMORY_BANKS
MEMORY_DATA_WIDTH
```

初始目标配置：

| 配置 | Core | Warp/Core | 逻辑线程/Warp | ALU Lane/Core |
|---|---:|---:|---:|---:|
| Minimal | 1 | 4 | 32 | 4 |
| Standard | 2 | 8 | 32 | 8 |
| Performance | 4 | 8 | 32 | 16 |
| ASIC Exploration | 可配置 | 可配置 | 32 | 4–32 |

上述配置为初始设计目标，而非固定实现限制。

硬件必须报告真实线程容量、寄存器资源和 Shared Memory 容量。

CUDA Block Size 不得超过硬件调度及驻留机制能够正确支持的范围。

## 9. RTL Simulation and Verification

使用真实 SystemVerilog RTL 和 Verilator 完成验证。

建立：

- ISA Functional Reference Model。
- Module-level Testbench。
- Full-system Testbench。
- Host Interface Model。
- External Memory Model。
- Kernel Binary Loader。
- Random Memory Latency。
- Random Backpressure。
- Instruction Trace。
- VCD/FST Waveform。
- Deadlock Detection。
- Performance Counter。

允许 Vortex SimX 作为隔离的外部参考后端，但不能复制其内部实现至原创硬件模型。

建立差分验证：

```text
CPU Golden Reference
         |
         +--- Independent Functional Simulator
         +--- Original GPGPU RTL
         +--- Vortex Reference Backend
         +--- FPGA Hardware
         +--- ASIC Gate-level Netlist
```

整数计算要求精确一致。

浮点计算依据目标指令语义、计算顺序和误差标准验证。

使用 SystemVerilog Assertions 检查：

- Warp 状态转换。
- 指令提交。
- Register File 回写。
- Scoreboard。
- Branch Reconvergence。
- Barrier 释放。
- Memory Request/Response。
- Ready/Valid。
- Reset。
- Cache 和 Atomic Operation。

不得使用 CPU 回退或行为级模型代替实际 RTL 执行。

## 10. CUDA Benchmark

使用真实 CUDA 源代码测试端到端编译和 RTL 执行。

Level 1：基础测试。

- Vector Addition。
- SAXPY。
- Integer Arithmetic。
- FP32 Arithmetic。
- Memory Copy。
- Thread Indexing。
- Branch Divergence。

Level 2：GPU 功能测试。

- Parallel Reduction。
- Prefix Sum。
- Shared Memory。
- Matrix Transpose。
- Histogram。
- Atomic Add。
- Atomic CAS。
- Warp Shuffle。
- Multi-block Scheduling。
- Multi-core Execution。

Level 3：实际计算负载。

- Naive GEMM。
- Tiled GEMM。
- Softmax。
- Layer Normalization。
- 2D Convolution。
- Stencil。
- BFS。
- SpMV。
- Basic Attention。

Level 4：公开 Benchmark。

- Rodinia。
- Hetero-Mark。
- CUDA Samples。
- PolyBench/GPU。

至少完成20项真实 RTL CUDA 测试。

不得将 CUDA 程序手工改写为专用硬件后冒充通用 GPU 执行。

合法使用 Benchmark，并记录所有输入规模、Block Size 和源代码修改。

## 11. FPGA 实现

使用与 ASIC 共享的核心 RTL。

支持 Xilinx Vivado/Vitis。

根据实际可用板卡确定最终目标 FPGA。

提供：

- FPGA Top-level RTL。
- AXI Interface。
- PCIe Interface。
- DDR/HBM Interface。
- FPGA Memory Wrapper。
- Clock and Reset。
- XDC/SDC Constraints。
- Synthesis Scripts。
- Place and Route Scripts。
- Bitstream Generation。
- Host Driver。
- Board-level Verification。

允许合法复用 FPGA 厂商提供的 PCIe、DDR、Clock 和 Memory IP，并明确标记其来源。

至少准备以下板级测试：

- Vector Addition。
- Reduction。
- Shared Memory。
- GEMM。

报告：

- LUT。
- FF。
- BRAM。
- URAM。
- DSP。
- Achieved Frequency。
- WNS/TNS。
- Kernel Execution Time。
- Memory Bandwidth。
- Host/Device Transfer Time。

必须明确区分 FPGA 工程准备完成、综合通过、布局布线通过、Bitstream 生成和实体板卡验证。

## 12. ASIC Design Flow

使用 Yosys + OpenROAD Flow Scripts 建立完整 RTL-to-GDSII 自动化实现流程。

官方工具：

- https://github.com/YosysHQ/yosys
- https://github.com/The-OpenROAD-Project/OpenROAD
- https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts

至少支持以下工艺平台：



### ASAP7

用于先进工艺预测性 PPA 评估。

实现：

- Standard Cell Mapping。
- SRAM/FakeRAM Macro Integration。
- Timing-driven Placement。
- Congestion Optimization。
- Clock Tree Synthesis。
- Physical Routing。
- Parasitic Extraction。
- Post-route Timing。
- Power Estimation。

ASAP7 结果仅作为预测性工艺下的设计评估，不得宣称已经满足商业7nm流片条件。



## 13. Yosys Logic Synthesis

建立真实 ASIC 综合流程，包括：

1. SystemVerilog Parsing。
2. RTL Elaboration。
3. Hierarchy Check。
4. Memory Inference。
5. SRAM Macro Mapping。
6. FSM Extraction。
7. Logic Optimization。
8. Technology Mapping。
9. ABC Optimization。
10. Gate-level Netlist Generation。

如果原生 Yosys 前端无法解析所使用的 SystemVerilog，应采用可复现的 Slang、sv2v 或其他兼容方案，并验证转换前后的设计等价性。

输出：

```text
synth.v
synth.json
synth.sdc
synthesis.log
cell_statistics.json
area_report.json
```

文件名可与实际 ORFS 版本保持一致。

综合检查必须覆盖：

- 无未解析模块。
- 无非法组合环。
- 无意外 Latch。
- 无 Multiple Driver。
- 无未映射的计算逻辑。
- 无错误的 Memory Mapping。
- 时钟约束完整。
- Reset 及 Clock Enable 行为正确。

对于合法 SRAM Macro Blackbox，必须具备对应时序和物理模型。

不得通过忽略关键模块获得综合通过。

## 14. OpenROAD Physical Design

必须完成以下物理设计阶段：

### 14.1 Floorplan

- Die Area。
- Core Area。
- Aspect Ratio。
- Core Utilization。
- IO Pin Placement。
- Macro Placement。
- Macro Halo。
- Routing Channel。
- Power Distribution Network。

GPU 采用面向 Compute Core 和 Memory Bank 的结构化 Floorplan。

优先保证：

- Register File 靠近执行单元。
- Shared Memory 靠近 Load/Store Unit。
- Cache 靠近相关 Compute Cluster。
- 多核 Interconnect 布局合理。
- 存储宏之间保留足够布线通道。

### 14.2 Placement

执行：

- Global Placement。
- Timing-driven Placement。
- Congestion-driven Optimization。
- Buffer Insertion。
- High-fanout Net Optimization。
- Detailed Placement。
- Placement Legalization。

### 14.3 Clock Tree Synthesis

完成：

- Clock Tree Construction。
- Clock Buffer Insertion。
- Clock Skew Analysis。
- Clock Latency Analysis。
- Setup/Hold Optimization。

尽量采用统一时钟域完成初期设计。

如存在多时钟域，必须实现并验证 CDC。

### 14.4 Routing

执行：

- Global Routing。
- Detailed Routing。
- Antenna Repair。
- Timing Repair。
- Congestion Repair。
- Routing DRC Check。

### 14.5 Finishing

执行：

- Parasitic Extraction。
- Post-route STA。
- Power Estimation。
- GDSII Generation。
- DEF Generation。
- SPEF Generation。
- Final Netlist Generation。
- 最终物理验证。

输出完整物理设计结果，而非只生成空壳 GDSII。

## 15. ASIC Hierarchical Physical Design

针对多核 GPU 规模较大、布局布线时间较长的问题，支持 Flat 和 Hierarchical 两种实现方式。

### Flat Flow

完整 GPU RTL 作为单一 Top Module 进行综合和布局布线。

用于小规模 GPU 和基准实验。

### Hierarchical Flow

按照实际设计层次划分：

```text
GPU_TOP
├── Command Processor
├── Compute Cluster 0
│   ├── SIMT Core 0
│   ├── SIMT Core 1
│   └── Local Memory
├── Compute Cluster 1
├── L2 Cache
├── Memory Interconnect
└── Host Interface
```

支持独立完成 Core 或 Cluster 的物理实现，并生成顶层集成需要的：

- GDS。
- LEF Abstract。
- Timing Model。
- Logical Netlist。
- Power Pin Definition。
- Physical Constraints。

在顶层将已经完成物理实现的模块作为 Hard Macro 集成。

不得仅将不同 GDS 文件简单拼接。

必须完成：

- 顶层逻辑连接。
- Macro Placement。
- Top-level Power Network。
- Top-level Clock Distribution。
- Top-level Routing。
- Cross-block Timing Analysis。
- Top-level DRC/LVS 检查（在工艺和工具支持条件下）。

比较 Flat 与 Hierarchical Flow 的：

- Runtime。
- Area。
- Wirelength。
- Congestion。
- WNS/TNS。
- Maximum Frequency。
- Physical Design Completion Rate。

## 16. Timing Constraints

提供真实、可解释的 SDC 约束。

包括：

- create_clock。
- Input/Output Delay。
- Clock Uncertainty。
- Clock Transition。
- Maximum Transition。
- Maximum Fanout。
- Maximum Capacitance。
- 必要的 Generated Clock。
- 经证明合理的 False Path。
- 经证明合理的 Multicycle Path。

禁止通过不合理的 False Path、Multicycle Path 或放宽时钟约束掩盖真实时序问题。

在不同工艺下进行 Clock Period Sweep，实际探索能够满足时序约束的最大运行频率。

必须同时检查 Setup 和 Hold。

报告：

- Target Clock Period。
- Critical Path。
- WNS。
- TNS。
- Setup Violation Count。
- Hold Violation Count。
- Unconstrained Endpoint Count。
- Achieved Frequency。

## 17. ASIC PPA Evaluation

建立可复现的 PPA 评估体系。

### Performance

- Clock Frequency。
- Critical Path Delay。
- Kernel Execution Cycles。
- Estimated Kernel Latency。
- IPC。
- FP32 Throughput。
- Integer Throughput。
- Memory Bandwidth。
- Warp Occupancy。

### Power

- Internal Power。
- Switching Power。
- Leakage Power。
- Clock Network Power。
- Memory Power。
- Total Power。

使用实际 CUDA RTL 仿真生成 VCD 或 SAIF Switching Activity，并通过工具支持的方式导入功耗分析。

验证信号映射及 Activity Coverage。

明确区分默认活动率估算、实际活动率驱动估算和真实硅片测量。

### Area

- Standard Cell Area。
- SRAM Macro Area。
- Register File Area。
- Cache Area。
- Sequential Cell Area。
- Combinational Cell Area。
- Buffer/Inverter Area。
- Core Area。
- Die Area。

面积必须包含所有必要硬件模块，不得遗漏存储器和互联。

### 综合指标

- Performance/mm²。
- GFLOPS/mm²。
- GFLOPS/W。
- Energy per Kernel。
- Energy per Operation。
- Performance per Watt。

性能计算必须使用经过验证的执行周期和对应配置的实际或明确标记的估算频率。

功耗指标必须注明 PDK、PVT Corner、电压、时钟频率、存储模型、工作负载及活动率来源。

## 18. ASIC Gate-level Verification

在逻辑综合完成后执行：

- RTL-to-Netlist Equivalence Check。
- Gate-level Functional Simulation。
- Reset Verification。
- Memory Macro Behavioral Verification。
- CUDA Kernel Execution Verification。

优先利用 Yosys Equivalence、SAT 或其他适用的形式等价工具检查综合前后逻辑一致性。

对于复杂模块，可采用分层等价验证。

存在无法证明的模块、Blackbox 或 SRAM 假设时，必须记录验证边界。

在具备 Gate-level Simulation 和 SDF 支持条件时，进一步执行：

- Post-synthesis Simulation。
- Post-layout Simulation。
- SDF Back-annotation。

至少准备以下门级测试：

- VecAdd。
- Reduction。
- Shared Memory。
- GEMM。

不得将 RTL 仿真通过直接等同于门级验证通过。

## 19. ASIC Physical Verification

在目标 PDK 支持条件下执行：

- DRC。
- LVS。
- Antenna Check。
- Power Connectivity Check。
- IR Drop Analysis。
- Electromigration Analysis。

报告实际可完成的验证范围。

必须明确区分：

```text
RTL-verified
Synthesis-passed
Floorplan-completed
Placement-completed
CTS-completed
Routing-completed
Timing-closed
GDSII-generated
DRC-clean
LVS-clean
Tapeout-ready
```

以上状态具有不同含义。

生成 GDSII 不代表时序收敛、DRC/LVS 通过或具备流片资格。

对于缺少真实 PDK Signoff Deck、SRAM 交付包或工艺模型的情况，不得宣称完成商业流片签核。

## 20. Architecture Design Space Exploration

利用 RTL Simulation 和 OpenROAD 建立自动化体系结构设计空间搜索。

搜索参数包括：

- Core 数量。
- Warp 数量。
- Physical Execution Lane 数量。
- Register File Banking。
- Register File Port 数量。
- Cache 容量。
- Shared Memory 容量。
- Memory Bank 数量。
- Pipeline Depth。
- FPU 数量。
- Interconnect Topology。
- Clock Period。
- Core Utilization。
- Macro Placement。

每组配置均执行相应的：

```text
Generate Configuration
        ↓
Generate RTL Configuration
        ↓
Compile CUDA Benchmark
        ↓
RTL Simulation
        ↓
Yosys Synthesis
        ↓
OpenROAD Physical Design
        ↓
Collect PPA Metrics
        ↓
Pareto Frontier Analysis
```

优先使用低成本综合和仿真筛选候选配置，再对优质候选执行完整布局布线。

输出 Performance、Power 和 Area 的 Pareto Frontier。

不得使用理论估算冒充完整物理设计结果。

## 21. 与 Vortex 的对比实验

Vortex 仅作为外部 Baseline。

采用合法方式在独立评估环境中运行 Vortex。

在相同或可解释的条件下比较：

- CUDA Benchmark Coverage。
- Execution Cycles。
- IPC。
- Warp Occupancy。
- Memory Stall。
- FPGA Resource Utilization。
- FPGA Frequency。
- ASIC Standard Cell Area。
- SRAM Macro Area。
- ASIC Frequency。
- ASIC Power。
- Performance/mm²。
- Performance/Watt。
- Energy per Kernel。

必须尽可能统一：

- PDK。
- Clock Constraints。
- Core 数量。
- Warp 数量。
- Execution Lane 数量。
- Memory Capacity。
- 浮点计算能力。
- Benchmark 输入。
- 综合优化设置。
- Memory Macro 假设。
- 物理设计评估边界。

不得预设原创 GPGPU 一定超过 Vortex。

分析原创微架构与 Vortex 在调度、数据通路、存储系统和物理组织上的实质差异。

## 22. 扩展研究能力

预留可扩展计算单元接口：

- Custom ISA Extension。
- Programmable Warp Scheduler。
- Elastic SIMT。
- Tensor Core。
- Systolic Array。
- Tile Computing Engine。
- Dataflow Engine。
- Custom Memory System。
- Custom Precision Arithmetic。

提供至少一个独立实现的自定义指令和执行单元示例。

完成：

```text
LLVM Intrinsic
      ↓
Custom Instruction
      ↓
RTL Functional Unit
      ↓
RTL Verification
      ↓
FPGA Synthesis
      ↓
ASIC PPA Evaluation
```

新增执行单元不得破坏已有 CUDA 兼容性。

## 23. 项目目录

```text
independent-gpgpu/
├── rtl/
│   ├── common/
│   ├── core/
│   ├── scheduler/
│   ├── execution/
│   ├── memory/
│   ├── interconnect/
│   ├── control/
│   ├── technology/
│   └── top/
├── spec/
│   ├── isa.md
│   ├── abi.md
│   ├── memory_model.md
│   └── microarchitecture.md
├── software/
│   ├── compiler_adapter/
│   ├── runtime/
│   └── driver/
├── sim/
│   ├── functional/
│   ├── verilator/
│   └── gate_level/
├── verification/
│   ├── unit/
│   ├── isa/
│   ├── cuda/
│   └── equivalence/
├── benchmarks/
├── fpga/
│   ├── xilinx/
│   
├── asic/
│   ├── openroad/
│   │   └── asap7/
│   │   
│   ├── synthesis/
│   ├── floorplan/
│   ├── constraints/
│   ├── macros/
│   ├── hierarchical/
│   └── physical_verification/
├── configs/
├── scripts/
├── third_party/
├── licenses/
├── results/
│   ├── rtl/
│   ├── fpga/
│   └── asic/
├── docs/
├── IP_PROVENANCE.md
├── ORIGINALITY_REPORT.md
├── THIRD_PARTY_NOTICES.md
├── SBOM.spdx.json
└── README.md
```

## 24. 自动化构建接口

提供一键构建和验证脚本：

```bash
./scripts/setup.sh
./scripts/build_toolchain.sh
./scripts/build_runtime.sh

./scripts/build_rtl.sh
./scripts/test_isa.sh
./scripts/test_cuda.sh
./scripts/test_differential.sh

./scripts/build_fpga.sh
./scripts/test_fpga.sh

./scripts/synth_asic.sh --pdk nangate45
./scripts/build_asic.sh --pdk nangate45

./scripts/build_asic.sh --pdk asap7
./scripts/build_asic.sh --pdk sky130

./scripts/test_gate_level.sh
./scripts/check_equivalence.sh
./scripts/check_physical.sh
./scripts/report_ppa.sh
./scripts/run_dse.sh
./scripts/audit_ip.sh
./scripts/generate_report.sh
```

上述为需要实现的项目接口，而非假设上游已经提供的命令。

通过固定版本的 ORFS 环境或 Docker 实现可复现构建。

ASIC Flow 应允许：

- 指定 PDK。
- 指定硬件配置。
- 指定 Clock Period。
- 指定 Flat/Hierarchical Flow。
- 指定 Memory Mapping。
- 保存全部日志和中间结果。
- 复用已完成的中间阶段。
- 自动生成 PPA 报告。

## 25. 开发顺序

Phase 1：软件栈复现、公开规范分析、知识产权边界确定。

Phase 2：独立设计 GPU ISA 兼容层及自主微架构。

Phase 3：实现最小可综合 SIMT Core，运行 RISC-V ISA Test。

Phase 4：打通 CuPBoP 到原创 RTL 的 CUDA VecAdd 执行链路。

Phase 5：使用 Yosys 对最小 GPU 进行真实 ASIC 综合，提前解决综合兼容性。

Phase 6：实现多 Warp、Shared Memory、Barrier、Atomic 和多 Core。

Phase 7：完成 CUDA Benchmark 和差分验证。

Phase 8：在 Nangate45 上完成最小 GPU 的完整 RTL-to-GDSII 流程。

Phase 9：完成 FPGA 工程和可获得条件下的实体板卡验证。

Phase 10：实现 SRAM Macro Mapping、ASIC Memory Banking 和多核物理设计。

Phase 11：完成 ASAP7 及条件允许下的 SKY130 物理实现。

Phase 12：执行门级验证、形式等价、PPA 评估和物理验证。

Phase 13：进行架构参数搜索，与 Vortex 完成对比。

Phase 14：原创性审计、技术报告和完整交付。

每个阶段必须实际运行相应测试，不能仅生成代码或计划。

## 26. 最终验收标准

项目必须交付：

1. 独立设计的完整 GPGPU SystemVerilog RTL。
2. CuPBoP 兼容编译器和 Runtime。
3. 完整 ISA、ABI 和微架构说明。
4. 至少20项真实 CUDA RTL 测试。
5. 至少两种 GPU 硬件配置。
6. 可复现的 Verilator RTL Simulation。
7. 完整 FPGA 综合、布局布线和部署工程。
8. Yosys 综合通过的 ASIC Gate-level Netlist。
9. 至少一种公开 PDK 下完成真实 OpenROAD RTL-to-GDSII 流程。
10. 至少完成最小 GPU 配置的时序和面积报告，并明确是否达到时序收敛。
11. 完整 Floorplan、Placement、CTS、Routing 和 GDSII 结果。
12. SRAM Macro 和存储面积处理说明。
13. 门级验证及等价验证结果。
14. ASIC PPA 和 FPGA 资源报告。
15. Vortex 对比实验。
16. 完整知识产权、原创性和第三方依赖报告。
17. 自动化构建脚本和可复现环境。
18. 完整源码及交付压缩包。

不得伪造 FPGA、RTL、ASIC 综合、布局布线、门级仿真或性能数据。

如果某项任务由于缺少实体 FPGA、EDA Tool License、PDK、SRAM Macro 或计算资源而无法完成，必须明确列出具体阻碍，并交付已经实际完成的部分。

最终原则：

Reuse the software ecosystem legally.

Design the GPU hardware independently.

Use a unified synthesizable RTL for simulation, FPGA, and ASIC.

Verify CUDA compatibility through actual hardware execution.

Evaluate architectural innovations through real physical implementation.


