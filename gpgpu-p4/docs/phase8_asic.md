# Phase 8：ASIC 实现（Nangate45）

本文记录最小 GPU 配置在 nangate45（45 nm 公开 PDK）上的 ASIC 实现结果。所有数字都来自实际运行，
没有运行过的步骤在第 1 节标记为未完成，不做推断。

## 1. 阶段状态

状态词表取自 `asic/README.md`（spec §19），各状态不可互换：生成 GDSII 不等于时序收敛、
不等于 DRC/LVS 通过、更不等于可流片。

| 阶段 | 状态 | 证据 |
|------|------|------|
| RTL 验证 | RTL-verified | `docs/phase7_report.md`，Verilator 门禁 + ISA + benchmark 回归 |
| Yosys 综合 | Synthesis-passed | `1_synth.json`：0 warning / 0 error |
| DC 综合 | Synthesis-passed | `dc_area.rpt` / `dc_qor.rpt` / `gpu_top_dc.v` |
| Floorplan | Floorplan-completed | `2_1_floorplan.odb`、`2_2_floorplan_macro.odb` |
| PDN | Floorplan-completed | `2_4_floorplan_pdn.odb`（pdngen 0 error） |
| Placement | Placement-completed | `3_1_place_gp_skip_io.odb` … `3_place.odb`（00:33 写出） |
| CTS | CTS-completed | `4_1_cts.odb`（05:08:18 写出，436,348,602 B）；见第 11 节 |
| Routing | 进行中 | `5_1_grt` 正在跑（带 `-allow_congestion`）；见第 11 节 |
| 时序收敛 | **未达成** | 见第 7 节：2 ns 目标下 WNS 为负，结构性问题 |
| GDSII | 未生成 | — |
| DRC | 未运行 | — |
| LVS | **无法运行** | 见第 8 节：平台无 LVS ruledeck |
| Tapeout | **不是候选** | FakeRAM 无 GDS，数据库不可制造 |

## 2. 流程与配置

| 项 | 值 |
|----|----|
| ORFS 镜像 | `openroad/orfs:26Q3-52-gc90beac09` |
| OpenROAD | `26Q3-173-gf5df0085c2` |
| 平台 | nangate45（FreePDK45 单元库 + FakeRAM 宏） |
| 设计 | `gpu_top`（nickname `gpu_min`），`configs/minimal.json` |
| 综合前端 | `SYNTH_HDL_FRONTEND = slang`（容器自带 yosys-slang） |
| 综合层次 | `SYNTH_HIERARCHICAL = 0`（扁平） |
| 存储映射 | `GPGPU_MEM_MAPPING = fakeram` |
| 时钟 | `core_clock` 2.0 ns；`vclk_core_clock` 为虚拟时钟 |
| 设计配置 | `asic/openroad/nangate45/gpu_config.mk` |
| 约束 | `asic/openroad/nangate45/constraint.sdc` |

与平台默认的偏离只有两处，都写在 `gpu_config.mk` 的注释里：

1. `MACRO_PLACE_HALO = 6 6`（平台默认 `22.4 15.12`）。宏本身占 1.23 mm²，平台默认 halo 会把 floorplan 翻倍。
2. `ADDER_MAP_FILE =`（空）。平台的 `extract_fa + techmap` 在 52,173 单元的后阐述网表上跑 75 分钟未结束
   （Yosys 0.64，约 15 GB RSS，单线程），因此关掉。后果是网表里没有平台推断的 `FA_X1`/`HA_X1`，
   加法器面积由 ABC 从 liberty 里自行选择。

## 3. Yosys 综合结果（ORFS）

来自 `logs/nangate45/gpu_min/base/1_synth.json`：

| 指标 | 值 |
|------|----|
| 实例总数 | 793,892 |
| 标准单元数 | 793,574 |
| 宏数 | 318 |
| 标准单元面积 | 1.30401e6 µm² = 1.30401 mm² |
| 宏面积 | 1.23197e6 µm² = 1.23197 mm² |
| 实例面积合计 | 2.53598e6 µm² = 2.53598 mm² |
| 网络数 / IO | 878,404 / 1,776 |
| warning / error | 0 / 0 |

`1_synth.odb` 的 sha1sum 前 20 位为 `d1c434140a258bb96c37`。对照跑（RTL `54a2964`）与主跑（RTL `815e9c2`）
产出完全相同的 sha1，说明 `54a2964 → 815e9c2` 的 DC 兼容修复没有改变网表。

## 4. DC 综合结果（Synopsys Design Compiler）

工具：DC Expert L-2016.03-SP1，wire load mode，典型库，1.1 V。
脚本 `scripts/compile4.tcl`（逐文件 `analyze -format sverilog -define GPGPU_ASIC_MEM`）。

| 指标 | 值 |
|------|----|
| 单元总数 | 716,737（组合 649,440 / 时序 66,259 / 宏 318） |
| buf/inv | 149,086（buf 67,918 / inv 81,168） |
| 端口 / 网络 | 160,517 / 945,564 |
| 组合面积 | 842,262.94 µm² |
| buf/inv 面积 | 98,634.13 µm² |
| 非组合面积 | 344,470.54 µm² |
| 宏面积 | 1,231,969.21 µm² |
| **单元面积合计** | **2,418,702.69 µm² = 2.4187 mm²** |
| 互连面积 | undefined（wire load 无 net area） |
| 建立时间 | 关键路径 85.53 ns，slack **−83.63 ns**，TNS **−140,791.62 ns**，违例路径 32,969，逻辑级数 1744 |
| 保持时间 | 0 违例 |
| `vclk_core_clock` | slack +0.85 ns，0 违例 |
| 动态功耗 | 930.4590 mW（cell internal 924.2360 mW / net switching 6.2231 mW） |
| 漏电功耗 | 73.1840 mW |
| 功耗分布 | memory 69.22% / register 28.33% / combinational 2.44% |
| 设计规则 | max_trans 0、max_cap 0（799,718 条网络） |
| 编译耗时 | CPU 248,686.28 s（69.1 h），wall 22,792.69 s（6.33 h） |

产物：`gpu_top_dc.v`（69,680,602 B，721 个 module）、`gpu_top_dc.ddc`（5,347,328 B）、
`gpu_top_dc.sdc`（139,978 B），以及 area / qor / timing_setup / timing_hold / power / violators / reference 报告。

宏面积 1,231,969.21 µm² 与 Yosys 侧的 1,231,969.20 µm² 一致，两条工具链的 318 个宏互相印证。

## 5. Floorplan、Macro Placement 与 PDN

### 5.1 数字

来自 `2_1_floorplan.json` 与 macro placement 日志：

| 指标 | 值 |
|------|----|
| Die 面积 | 7.25642e6 µm² = 7.2564 mm² |
| Core 面积 | 7.24240e6 µm² = 7.2424 mm² |
| Die 尺寸 | 2693.78 × 2693.78 µm |
| Floorplan 区域 | (1.14, 1.40) – (2692.68, 2692.20) |
| 实例数（floorplan 后） | 814,978（标准单元 814,660 + 宏 318） |
| 实例面积 | 2.54789e6 µm²（标准单元 1.31592e6 + 宏 1.23197e6） |
| 设计利用率 | 0.351803（标准单元 0.21894） |
| 宏含 halo 面积 | 1,723,428.72 µm²（base halo 四周各 6 µm） |
| 行数 / site 数 | 1,922 / 27,227,052 |
| 制造格点 | 10 DBU |
| warning / error | 3（EST-0027、IFP-0028、RSZ-0062）/ 0 |

macro placement 由 `rtl_macro_placer` 完成（`-max_num_level 2 -halo_width 6 -halo_height 6 -min_ar 0.33`），
耗时 3840 s（p7 实测）。它没能达到 0.482 的目标利用率，实际调整到 0.5227（`MPL-0055`）。

### 5.2 PDN-0179 根因与修复

第一次完整跑到 `2_4_floorplan_pdn` 时失败：

```text
[WARNING PDN-0178] Remaining channel (1.1400, 1.3150) - (1039.3800, 5.1350) on metal4 for nets: VDD
[WARNING PDN-0178] Remaining channel (1542.9000, 1.3150) - (2692.6800, 5.1850) on metal4 for nets: VDD
[WARNING PDN-0178] Remaining channel (2102.9000, 1.3150) - (2692.6800, 5.1850) on metal4 for nets: VDD
[ERROR PDN-0179] Unable to repair all channels.
```

**根因是几何冲突，不是配置写错。**

1. `rtl_macro_placer` 用 6 µm base halo 摆放 318 个宏，宏阵列距四条 core 边只有 5.87–6.01 µm。
2. PDN 网格（`grid_strategy-M1-M4-M7.tcl`）给每个宏留 2.0 µm halo，边界上因此留下约 3.8–4.0 µm 的窄缝。
3. metal4 strap（宽 0.48 µm、pitch 56 µm）放不进这么窄的缝。
4. pdngen 修缝的唯一手段是把宏 halo 长大到把缝吃掉，但它拒绝把 halo 长到标准单元行上
   （`PDN-0008`，报错给出本设计允许的最大 halo 是 2.13 / 2.275 / 2.05 / 3.325 µm）。
5. 关键一环：nangate45 平台设了 `TAPCELL_TCL`，所以 `flow/scripts/tapcell.tcl` 里的 `cut_rows` **从未被调用**；
   行是 `tapcell` 命令自己用默认 2 µm halo 切的，正好卡住 halo 生长。

**试验矩阵**（都在同一份 `2_3_floorplan_tapcell.odb` 上做）：

| 方案 | 结果 |
|------|------|
| 平台默认（宏 halo 2.0） | `PDN-0179`，3 条 channel 残留（复现） |
| 宏网格 halo 改 4.0 / 6.0 / 8.0 | `PDN-0008` halo 与行重叠，更糟 |
| 删掉最低宏之下的行（92 行） | pdngen 通过 |
| **`cut_rows -halo_width_x 6.2 -halo_width_y 6.2`** | **pdngen 通过，PDN-0178/0179 全部消失** |

**落地方式**：`asic/openroad/nangate45/hook_pre_tapcell.tcl`，由 `gpu_config.mk` 里的
`export PRE_TAPCELL_TCL = $(DESIGN_HOME)/hook_pre_tapcell.tcl` 挂到 tapcell 之前。
`PRE_TAPCELL_TCL` 在 `variables.yaml` 里属于 `floorplan` 阶段，不会被 `erase_non_stage_variables` 抹掉。

**代价**（主跑实测）：行 1,922 → 2,560，site 27,227,052 → 20,705,611。其中约 4.6 M site 本来就是宏本体，
净损失约 0.34 mm² 的可布行面积。2_3 之后插入 5,120 个 endcap 与 16,065 个 tapcell，
设计面积 2,553,528 µm²，利用率仍报 35%。

这个 hook 只改 floorplan，不动 RTL、网表、SDC 与 PDN 网格定义。

## 6. SRAM 宏清单（318 个）

宏类型与数量来自 `1_2_yosys.v` 的实例统计，尺寸来自平台 LEF。

| 宏 | 数量 | LEF 尺寸 (µm) | 单个面积 (µm²) | 合计 (µm²) | 用途 |
|----|------|----------------|-----------------|------------|------|
| `fakeram45_32x64` | 274 | 36.860 × 62.000 | 2,285.320 | 626,177.68 | 寄存器堆 bank |
| `fakeram45_256x96` | 20 | 115.140 × 119.000 | 13,701.660 | 274,033.20 | L2 数据阵列（每 512 bit 行 5 个） |
| `fakeram45_1024x32` | 8 | 152.190 × 107.800 | 16,406.082 | 131,248.66 | 共享内存 bank（每 64 bit bank 2 个） |
| `fakeram45_128x256` | 4 | 151.810 × 223.900 | 33,990.259 | 135,961.04 | L1D 数据阵列（每 512 bit 行 2 个） |
| `fakeram45_256x48` | 4 | 115.710 × 67.200 | 7,775.712 | 31,102.85 | L2 tag 阵列 |
| `fakeram45_256x32` | 4 | 78.660 × 64.400 | 5,065.704 | 20,262.82 | L2 数据阵列（每 512 bit 行 1 个） |
| `fakeram45_128x32` | 4 | 78.470 × 42.000 | 3,295.740 | 13,182.96 | L1D tag 阵列（每 40 bit 项 2 个） |
| **合计** | **318** | — | — | **1,231,969.21** | — |

合计与 `synth__design__instance__area__macros`（1.23197e6）以及 DC 报告的 1,231,969.213379 µm² 一致。
宏面积占实例总面积 48.6%，因此任何 PPA 结论都必须带宏一起看（spec §7）。

## 7. 时序与功耗

| 来源 | 时钟 | WNS | TNS | 备注 |
|------|------|-----|-----|------|
| DC（wire load） | 2.0 ns | −83.63 ns | −140,791.62 ns | 32,969 条违例路径，1744 级逻辑 |
| OpenSTA（floorplan 阶段） | 2.0 ns | −49.2054 ns | −147,322 ns | fmax(core_clock) = 19.53 MHz |
| OpenSTA（floorplan 阶段） | `vclk_core_clock` | +0.0428 ns | 0 | fmax = 715.9 MHz |

| 来源 | internal | switching | leakage | 合计 |
|------|----------|-----------|---------|------|
| DC | 924.2360 mW | 6.2231 mW | 73.1840 mW | 930.4590 mW 动态 + 73.1840 mW 漏电 |
| OpenSTA（floorplan） | 0.918532 W | 0.00793155 W | 0.0746021 W | 1.00107 W |

**结论：时序未收敛，且是结构性问题。** 关键路径从 `u_lsu/size_q_reg` 出发，终点是共享内存宏的 `wd_in`，
组合级数 1744。2 ns 目标下两条工具链都给出大幅负 slack；按关键路径长度折算，core_clock 的实际可达频率在
20 MHz 量级。这与 Phase 9 的 FPGA 结果同源（Vivado 在 100 MHz 下 WNS ≈ −28.5 ns，route 阶段 −32.5 ns）。
因此本阶段状态只能写到 `Floorplan-completed`，不能写 `Timing-closed`。

## 8. 已知阻碍

1. **nangate45 无 LVS ruledeck**：`platforms/nangate45/lvs/` 不存在，`KLAYOUT_LVS_FILE` 指向不存在的路径，
   `make lvs` 无法运行。
2. **FakeRAM 无 GDS**：合并 GDSII 中每个宏是空 cell（`GDS_ALLOW_EMPTY = fakeram.*`），DRC 只覆盖标准单元与布线区，
   宏内部未验证，数据库不可制造、非流片候选。
3. **无 Nangate 标准单元 Verilog 仿真模型**（服务器无外网）：门级仿真阻塞，Phase 12 需改用 liberty 形式等价。
4. **`extract_fa` 被关闭**：见第 2 节。
5. **DC 只能 16 核**：`set_host_options -max_cores 24` 被 `CMD-019` 拒绝。
6. **读侧 stall 的周期代价**：为消除组合环，`rf_wready` 门控改为读侧 stall，实测带来 0.7–2.5% 的周期代价。
7. **`level2/atomic_cas` 已知工具链限制**：该 benchmark 在两侧（generic 与 ASIC 映射）都不通过，结果一致。

## 9. 复现命令

```bash
# EDA 服务器（96 核，无外网）
export VERILATOR=$HOME/tools/verilator-5.046/bin/verilator
export OBJCACHE=""
export JOBS=2
export NUM_CORES=24

# 综合 + 物理实现（ORFS）
bash scripts/synth_asic.sh --pdk nangate45 --config minimal --target all --jobs 24

# PPA 报告与物理检查
bash scripts/report_ppa.sh --pdk nangate45
bash scripts/check_physical.sh --pdk nangate45 --skip-lvs

# 门禁
bash scripts/lint_rtl.sh minimal
bash tests/isa/run_tests.sh minimal
ASIC_MEM=1 bash tests/bench/run_bench.sh level1/vecadd minimal
```

## 10. 待补

- Routing / GDSII 的实际结果（`5_1_grt` 进行中，见第 11 节）
- KLayout DRC 结果
- `report_ppa.sh`、`check_physical.sh` 的输出

## 11. CTS 与全局布线的实际结果（2026-12-06）

### 11.1 CTS

`4_1_cts.odb` 于 05:08:18 写出（436,348,602 B），`4_cts.odb` 于 05:08:24。该步骤墙钟
2 小时 52 分 31 秒，CPU user 19385.50 s / sys 2908.42 s（215%），峰值内存 31,412,848 KB。

`repair_timing` 的调用是
`repair_timing -setup_margin 0 -hold_margin 0 -repair_tns 10 -max_passes 30 -verbose`，
耗时 6935 s，分两段：

| 阶段 | 结束方式 | 结果 |
|------|----------|------|
| setup | `-max_passes 30` 在第 1200 轮停止 | WNS −77.747 ns，端点 TNS −3,419,889.8 ns |
| hold | 第 62000 轮打出 `final` 行后自行结束 | WNS −25.696 ns，TNS −889,643.750 ns；`[WARNING RSZ-0066] Unable to repair all hold violations`；`Resized 289 instances`、`Inserted 4894 hold buffers`，该段耗时 4296.57 s |

最差端点始终是异步复位引脚
`g_core[0].g_l1i.u_l1i.g_way[1].u_dat.hold_q[308]$_DFF_PN0_/RN`。LEC 通过
（`Repair timing output passed lec test`），随后 `detailed_placement` 合法化 842,021 个
单元、0 失败（70.37 s）。步骤末尾 `report_design_area` 报
`Design area 2582117 um^2 36% utilization`；`detailed_placement` 自己的数字是 core area
7,242,395.83 µm²、instances area 1,363,849.56 µm²、utilization 18.8%。两者口径不同，
都照录，不互相换算。

### 11.2 全局布线

`5_1_grt` 的时间不在时序修复上。`pin_access` 用了 667 s（上一轮 793 s），随后
`global_route` 立刻进入拥塞处理：

```
[INFO GRT-0101] Running extra iterations to remove congestion.
[INFO GRT-0102] Start extra iteration 1/30
```

上一轮在 4.6 小时里只走到 14/30，约 20 分钟一轮。`congestion-5.rpt` 与
`congestion-10.rpt` 各有 20,000 条溢出（报告条数封顶），每条是
`capacity:9 usage:14 congestion:5` 这种量级，涉及的网络几乎全是 SRAM 宏的数据总线
（`macro_rdata` / `bank_rdata` / `rf_wdata`），即宏引脚附近的绕线拥塞。30 轮之后仍有
溢出时 `global_route` 会报错，步骤无法自行完成。

因此 `gpu_config.mk` 增加了三个开关（后两个与第三个由用户选择）：

| 变量 | 作用 |
|------|------|
| `SKIP_CTS_REPAIR_TIMING = 1` | `4_1_cts` 不调用 `repair_timing_helper` |
| `SKIP_INCREMENTAL_REPAIR = 1` | `5_1_grt` 不调用 `repair_design_helper` 与 `repair_timing_helper` |
| `GLOBAL_ROUTE_ARGS = -allow_congestion` | 允许全局布线带着残留溢出结束 |

**`SKIP_CTS_REPAIR_TIMING` 在本轮没有实际生效**：`4_1_cts.odb` 已经存在，make 从
`4_cts.odb` 续跑 `5_1_grt`，CTS 没有重做，所以当前的 CTS 结果仍然是带修复的那一版
（见 11.1）。要让 CTS 也完全不修复，必须删掉 `4_1_cts.odb` 重跑。

## 12. 本轮的一次判断错误与代价

2026-12-06 我在观察 `4_1_cts` 的 hold 修复时，看到 WNS/TNS 连续上万轮不变、每轮 0 个
改动，据此判断「这个 pass 不会自行结束」，并按用户「停掉」的指令杀掉了运行。**这个
判断是错的**：

- hold 修复在第 62000 轮打出了 `final` 行并自行结束（见 11.1），`4_1_cts.odb` 当时
  已经写出。
- 我停掉的运行已经通过 CTS，正在 `5_1_grt` 里跑了约 5 小时。`5_1_grt` 只在结束时写
  `5_1_grt.odb`，没有中间 checkpoint，**这段全局布线进度全部损失**，重启后必须从
  `pin_access` 重来。

教训记在这里：`repair_timing` 的 hold 阶段在长时间 0 改动之后仍可能恢复并自行结束；
判断「不会结束」要等到它真的越过了工具自己的终止条件，而不是看到平台期就下结论。
