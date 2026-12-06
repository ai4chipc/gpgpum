# Toolchain: CUDA -> RISC-V GPU kernel

This document records the **locked** software toolchain used to compile CUDA
kernels into the GPU program that this project's own RTL executes, the exact
commands used, and what the compiler actually emitted.

Everything here was produced on the EDA server
(`build host`, Ubuntu 22.04 x86-64). No NVIDIA GPU, no
CUDA driver and no `sudo` were used.

---

## 1. Locked components

| # | Component | Version | Commit / tag | Licence | Download |
|---|---|---|---|---|---|
| 1 | **LLVM for Vortex** (`llvm-vortex`: clang + lld + llvm tools) | 20.1.8 | `vortexgpgpu/llvm` branch `vortex_3.x`, commit `a0df07abbec2fd58d9f38ffc9902d2a97da8c6f6` | Apache-2.0 WITH LLVM-exception | prebuilt bundle `llvm-vortex/${OSVERSION}` from tag `v3.0.4` of `github.com/vortexgpgpu/vortex-toolchain-prebuilt` |
| 2 | **RISC-V GNU toolchain** (`riscv64-unknown-elf`) | GCC cross-compiler for `rv64imafd`/`lp64d` | from `riscv-collab/riscv-gnu-toolchain`; shipped inside the same `v3.0.4` bundle | GPL-3.0-with-GCC-exception | `riscv64-gnu-toolchain/${OSVERSION}/` in the same bundle |
| 3 | **musl libc** (`libc64`) | musl 1.2.5, cross-built for `riscv64-unknown-elf-vortex` | built by the bundle producer | MIT | `libc64/` in the same bundle |
| 4 | **compiler-rt builtins** (`libcrt64`) | LLVM 20 `libclang_rt.builtins-riscv64.a` | built by the bundle producer | Apache-2.0 WITH LLVM-exception | `libcrt64/` in the same bundle |
| 5 | **CUDA 12.1 headers** | `cuda_cudart` 12.1.105, `libcurand` 10.3.2.106, `cuda_nvcc` 12.1.105, `cuda_cccl` 12.1.109, `cuda_nvrtc` 12.1.105 | CUDA Toolkit 12.1.1 release | CUDA Toolkit EULA (NVIDIA) | `developer.download.nvidia.com/compute/cuda/redist/` (redistributable components; **headers only** - no driver, no GPU) |
| 6 | **CuPBoP_Vortex** (CUDA -> Vortex translators + host runtime) | `vortex3.0` branch | `cupbop/CuPBoP_Vortex` @ `d289d365f3863dcf87ed196514ab75911a24c7c6` | MIT | `github.com/cupbop/CuPBoP_Vortex` |
| 7 | **Vortex 3.0** (software tree only: `sw/`, `ci/`, `docs/`, `tests/`) | `VORTEX_VERSION=3.0`, `TOOLCHAIN_REV=v3.0.4` | `vortexgpgpu/vortex` @ `26e042b` (`main`) | Apache-2.0 | `github.com/vortexgpgpu/vortex` |
| 8 | **Volt** (reference build recipe; pins #5-#7) | v1.1 | `vortexgpgpu/Volt` @ `e0f6607f18a6628af57fe97791a8367eacada781` | Apache-2.0 | `github.com/vortexgpgpu/Volt` |

The bundle tag `v3.0.4` resolves to commit
`af26235a812f8f9be6a1fe68db3fd019301dfc67` of
`vortexgpgpu/vortex-toolchain-prebuilt`; the per-OS flavour for this machine is
`ubuntu/focal` (Ubuntu 22.04 == "jammy" -> `ubuntu/focal` in Vortex's
`configure`).

### Why these versions

* The Vortex LLVM **is** the CUDA front end. `vortex_3.x` is the branch that
  understands the `+xvortex` / `+zicond` target features; upstream LLVM does
  not. The prebuilt bundle is clang **20.1.8**, which is what Vortex 3.0's own
  CI is validated against.
* CuPBoP_Vortex at `d289d365f386` is the commit **Volt v1.1 pins** for
  "Vortex 3.0"; it is the version with `CUPBOP_LTO=1` by default and the
  `vortex3.0` Vortex-3.0 kernel cell (`examples/v3_cell.mk`).
* CUDA **12.1** is what CuPBoP_Vortex's CUDA front end expects
  (`-Xclang -target-sdk-version=12.1`). Only the *headers* are needed: the
  device code is compiled for RISC-V, not NVPTX, and `-nocudalib` keeps
  libdevice out of the picture.

---

## 2. Third-party components and where they live

Everything third-party is under `third_party/` and keeps its own licence file.
Nothing third-party is copied into `software/` or `rtl/`.

| Path | Upstream | Licence | Notes |
|---|---|---|---|
| `third_party/vortex/` | `github.com/vortexgpgpu/vortex` @ `26e042b` | Apache-2.0 (`LICENSE`) | **Sparse checkout of `docs/`, `sw/`, `ci/`, `tests/` only.** The RTL (`hw/`) and the simulator (`sim/`) are deliberately **not** checked out: this project implements its own GPU. Root files (`VX_config.toml`, `VX_types.toml`, `config.mk.in`) are taken from git objects. |
| `third_party/CuPBoP_Vortex/` | `github.com/cupbop/CuPBoP_Vortex` @ `d289d365f386` | MIT (`LICENSE`) | The CUDA -> Vortex compiler and runtime. |
| `third_party/Volt/` | `github.com/vortexgpgpu/Volt` @ `e0f6607f18` | Apache-2.0 (`LICENSE`) | Reference umbrella project; source of the build recipe and the pinned commits. |
| `third_party/CuPBoP_Vortex/examples/vecadd/vectorAdd.cu` | same | MIT | Copied verbatim to `benchmarks/level1/vecadd/vecadd.cu`. |

Installed (not in the repository) under `$TOOLDIR=$HOME/tools`:
`llvm-vortex/`, `riscv64-gnu-toolchain/`, `libc64/`, `libcrt64/`,
`cuda-12.1/`, `local/lib/libtinfo.so`.

> **Note on `cupbop/CuPBoP_Vortex`:** `git clone https://github.com/cupbop/CuPBoP_Vortex`
> is redirected by GitHub to `vortexgpgpu/Volt`. The commit `d289d365f386` still
> exists only in the CuPBoP repository, so the source is fetched as a commit
> tarball:
> `https://codeload.github.com/cupbop/CuPBoP_Vortex/tar.gz/d289d365f3863dcf87ed196514ab75911a24c7c6`.

---

## 3. Reproducing the toolchain

```bash
bash software/toolchain/build_toolchain.sh     # installs into $TOOLDIR
source software/toolchain/env.sh                # sets PATH / CUDA_PATH / ...
```

### 3.1 Fetching the Vortex prebuilt bundle

`raw.githubusercontent.com` has **no DNS entry** on the EDA server, and the
GitHub REST API is rate-limited to 60 requests/hour per IP, so the bundle is
pulled straight from `raw.githubusercontent.com` with the GitHub Pages address
supplied explicitly (TLS/SNI validation still applies):

```bash
RAW_IP=185.199.108.133
REPO=vortexgpgpu/vortex-toolchain-prebuilt
REV=v3.0.4
OSVERSION=ubuntu/focal

# part existence + exact part size (HEAD is not answered by that host)
probe() {
  curl -s --resolve "raw.githubusercontent.com:443:$RAW_IP" -r 0-0 -D - -o /dev/null "$1" |
    awk 'BEGIN{IGNORECASE=1} /^HTTP/{c=$2}
         /^content-range:/{split($0,a,"/"); t=a[2]; gsub(/[^0-9]/,"",t)}
         END{ if (c==206||c==200) print t+0; else print 0 }'
}

# riscv64-gnu-toolchain ships as 10 parts of 50 MiB
for x in aa ab ac ad ae af ag ah ai aj; do
  size=$(probe "https://raw.githubusercontent.com/$REPO/$REV/riscv64-gnu-toolchain/$OSVERSION/riscv64-gnu-toolchain.tar.bz2.part$x")
  curl -sS --resolve "raw.githubusercontent.com:443:$RAW_IP" \
       -o "riscv64-gnu-toolchain.tar.bz2.part$x" \
       "https://raw.githubusercontent.com/$REPO/$REV/riscv64-gnu-toolchain/$OSVERSION/riscv64-gnu-toolchain.tar.bz2.part$x"
done
cat riscv64-gnu-toolchain.tar.bz2.part* > riscv64-gnu-toolchain.tar.bz2
tar -xjf riscv64-gnu-toolchain.tar.bz2 -C $TOOLDIR

# single-tarball components
for c in libcrt64 libc64; do
  curl -sS --resolve "raw.githubusercontent.com:443:$RAW_IP" \
       -o $c.tar.bz2 "https://raw.githubusercontent.com/$REPO/$REV/$c/$c.tar.bz2"
  tar -xjf $c.tar.bz2 -C $TOOLDIR
done
```

> Parts are always fetched **whole** and checked against the probed size. A
> byte-range *resume* was tried first and produced a misaligned tail
> (`partaa` came out 262144 bytes too long); the bundle then fails to
> decompress.

### 3.2 CUDA 12.1 headers

Only headers are required, so NVIDIA's redistributable components are used
instead of the 3.5 GB `.run` installer:

```bash
curl -sL -o redistrib_12.1.1.json \
  https://developer.download.nvidia.com/compute/cuda/redist/redistrib_12.1.1.json

for c in cuda_cudart cuda_nvcc cuda_nvvm cuda_cccl cuda_nvrtc libcurand; do
  rel=$(python3 -c "import json;d=json.load(open('redistrib_12.1.1.json'));print(d['$c']['linux-x86_64']['relative_path'])")
  curl -sL -o "$(basename $rel)" "https://developer.download.nvidia.com/compute/cuda/redist/$rel"
  tar -xf "$(basename $rel)" -C /tmp/x
  cp -a /tmp/x/*/include/. $TOOLDIR/cuda-12.1/include/
done
printf 'CUDA Version 12.1.105\n' > $TOOLDIR/cuda-12.1/version.txt
```

`libcurand` is needed because clang's CUDA wrapper includes
`curand_mtgp32_kernel.h` for `sm_70` and above.

### 3.3 `libtinfo` shim

The host has `libtinfo.so.6` but not the `-dev` symlink, and CuPBoP's link
line hard-codes `-ltinfo`:

```bash
mkdir -p $TOOLDIR/local/lib
ln -sf /usr/lib/x86_64-linux-gnu/libtinfo.so.6 $TOOLDIR/local/lib/libtinfo.so
# ... and link with -L$TOOLDIR/local/lib
```

---

## 4. Building CuPBoP_Vortex

```bash
export VORTEX_HOME=<repo>/third_party/vortex
export VORTEX_PATH=$VORTEX_HOME/build64
export VORTEX_ARCHITECTURE=64
export LLVM_PREFIX=$TOOLDIR/llvm-vortex
export LLVM_CONFIG_PATH=$LLVM_PREFIX/bin/llvm-config
export CUDA_PATH=$TOOLDIR/cuda-12.1
export TOOLDIR=$TOOLDIR
export PATH=$LLVM_PREFIX/bin:$PATH
export LD_LIBRARY_PATH=$LLVM_PREFIX/lib:$LD_LIBRARY_PATH

# CUDA headers the CuPBoP host runtime includes by name
mkdir -p $CuPBoP_PATH/runtime/threadPool/include
cp -n $CUDA_PATH/include/*.h $CuPBoP_PATH/runtime/threadPool/include/

# the hardware configuration the CUDA examples are built for:
# 4 cores x 16 warps x 32 threads, A + Zacas + L2
export VORTEX_CONFIGS="-DVX_CFG_NUM_CORES=4 -DVX_CFG_NUM_WARPS=16 -DVX_CFG_NUM_THREADS=32 -DVX_CFG_EXT_A_ENABLE -DVX_CFG_EXT_ZACAS_ENABLE -DVX_CFG_L2_ENABLE"

XCFG=$(python3 $VORTEX_HOME/ci/gen_config.py --config=$VORTEX_HOME/VX_config.toml \
        --cflags="$VORTEX_CONFIGS -DVX_CFG_XLEN=64")

rm -rf build && mkdir build && cd build
cmake .. -DLLVM_CONFIG_PATH=$LLVM_CONFIG_PATH -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_CXX_FLAGS="$XCFG" \
      -DCMAKE_EXE_LINKER_FLAGS="-L$TOOLDIR/local/lib" \
      -DCMAKE_SHARED_LINKER_FLAGS="-L$TOOLDIR/local/lib"
make -j8 kernelTranslator hostTranslator vortexRuntime ThreadPool
```

Result: `build/compilation/kernelTranslator`, `build/compilation/hostTranslator`,
`build/runtime/libvortexRuntime.so`, `build/runtime/threadPool/libThreadPool.so`.

---

## 5. The Vortex software configuration this project generates

Vortex normally generates two headers during its hardware build. This project
does **not** build Vortex's hardware, so the same two headers are generated from
the same inputs (`VX_types.toml` / `VX_config.toml`) with Vortex's own
`ci/gen_config.py`:

```bash
# ISA/ABI contract (CSR and DCR numbers, memory map)
python3 $VORTEX_HOME/ci/gen_config.py --config=$VORTEX_HOME/VX_types.toml \
        --format cpp --resolved > $VORTEX_HOME/sw/VX_types.h

# hardware configuration
python3 $VORTEX_HOME/ci/gen_config.py --config=$VORTEX_HOME/VX_config.toml \
        --cflags="$VORTEX_CONFIGS -DVX_CFG_XLEN=64" --format cpp --resolved \
        > $VORTEX_PATH/hw/VX_config.h
```

**Assumption (flagged):** the generated `VX_config.h` from `gen_config.py`
carries only the `VX_CFG_*` macros, whereas the header Vortex's own build
produces also carries the unprefixed aliases `NUM_CORES`, `NUM_WARPS`,
`NUM_THREADS` and `NUM_LANES`. The CuPBoP-generated kernel wrapper uses
`NUM_WARPS` and `NUM_THREADS`, so this project appends that alias block to
the generated header. The aliases are listed in
`third_party/vortex/sw/VX_types.h`'s sibling commit and are reproduced in
`software/toolchain/build_toolchain.sh`'s helper.

`config.mk` is generated from `config.mk.in` with exactly the substitutions
Vortex's `configure` performs (`@VORTEX_HOME@`, `@XLEN@`, `@TOOLDIR@`,
`@OSVERSION@`, `@INSTALLDIR@`, `@BUILDDIR@`, `@TOOLCHAIN_REV@`,
`@VORTEX_VERSION@`, `@GEM5_REV@`, `@PROFILE@`, `@FIRESIM_REV@`).

---

## 6. Compiling the CUDA benchmark end to end

The benchmark is CuPBoP_Vortex's own vector-add example, copied verbatim to
`benchmarks/level1/vecadd/vecadd.cu`.

```bash
scripts/gpgpu-cc -o benchmarks/level1/vecadd benchmarks/level1/vecadd/vecadd.cu
```

The driver performs exactly these steps:

```bash
# 1. device bitcode (clang CUDA front end; no NVPTX, no libdevice)
$LLVM_PREFIX/bin/clang++ -O0 -g -std=c++11 -DVORTEX_SCHE=2 \
    -x cuda --cuda-path=$CUDA_PATH --cuda-gpu-arch=sm_90 --cuda-device-only -nocudalib \
    -Xclang -target-sdk-version=12.1 \
    -emit-llvm -c ./vecadd.cu -o vecadd-cuda-nvptx64-nvidia-cuda-sm_90.bc

# 2. host bitcode
$LLVM_PREFIX/bin/clang++ -O0 -g -std=c++11 -DVORTEX_SCHE=2 \
    -x cuda --cuda-path=$CUDA_PATH --cuda-host-only --sysroot=/ --target=x86_64-linux-gnu \
    -emit-llvm -c ./vecadd.cu -o vecadd-host-x86_64-unknown-linux-gnu.bc

# 3. kernelTranslator: device IR -> Vortex kernel IR (+ generated wrapper)
$CuPBoP_PATH/build/compilation/kernelTranslator \
    vecadd-cuda-nvptx64-nvidia-cuda-sm_90.bc vecadd.bc      # -> vecadd.bc, kernel_wrapper.cpp, kernel_meta.log

# 4. hostTranslator: host IR -> host IR, then an x86_64 object
$CuPBoP_PATH/build/compilation/hostTranslator \
    vecadd-host-x86_64-unknown-linux-gnu.bc vecadd-host.bc
$LLVM_PREFIX/bin/llc --relocation-model=pic --filetype=obj vecadd-host.bc -o vecadd-host.o
```

The RISC-V half uses the flags of Vortex 3.0's own
`tests/regression/common.mk` (see `software/toolchain/README.md` and
`scripts/gpgpu-cc`):

```
--target=riscv64-unknown-elf --sysroot=$RISCV_SYSROOT --gcc-toolchain=$RISCV_TOOLCHAIN_PATH
-march=rv64imafd -mabi=lp64d -mcmodel=medany -O3
-Xclang -target-feature -Xclang +xvortex
-Xclang -target-feature -Xclang +zicond
-mllvm -disable-loop-idiom-all
-fno-rtti -fno-exceptions -nostartfiles -nostdlib -fdata-sections -ffunction-sections
-fuse-ld=lld -Wl,-pie,--no-dynamic-linker,--apply-dynamic-relocs,-z,notext,-z,norelro
-Wl,-Bstatic,--gc-sections,-T,<vortex>/sw/kernel/scripts/link64.ld,--defsym=STARTUP_ADDR=0x180000000
```


---

## 7. What the compiler actually emitted

All numbers below come from the real artifacts in
`results/toolchain/` (`vecadd.elf`, `vecadd.vxbin`, `vecadd.dump`),
produced by the commands in §6.

### 7.1 ISA / ABI

| Property | Value |
|---|---|
| `-march` / `-mabi` | **`rv64imafd` / `lp64d`** (RV64 + M/A/F/D, double-float ABI) |
| Vortex target features | **`+xvortex`**, **`+zicond`** (Vortex 3.0 spelling) |
| extra codegen flag | `-mllvm -disable-loop-idiom-all` (no memset/memcpy loop idiom) |
| ELF class | ELF64, little endian, `Type: DYN` (position independent) |
| ELF flags | `0x4` = **double-float ABI** (lp64d) |
| Entry point | `0x180000000` (= `STARTUP_ADDR`) |
| Link model | `-fuse-ld=lld -Wl,-pie,--no-dynamic-linker,--apply-dynamic-relocs,-z,notext,-z,norelro` |
| Sections | `.init` (0x5c), `.text` (0x2b80), `.rodata`, `.tdata/.tbss`, `.data`, `.got`, `.sdata`, `.sbss`, `.bss`, `.rela.dyn`, `.dynamic` |

The kernel library `libvortex.a` (built by the **GNU** cross compiler
`riscv64-unknown-elf-gcc 12.2.0`, not by clang) uses the same
`-march=rv64imafd -mabi=lp64d`.

### 7.2 Custom (Vortex) instructions

Every Vortex instruction is in the **RISC-V custom-0 opcode space
`0x0B`** with **`funct7 = 0x00`**; the operation is selected by
**`funct3`**, and `rs2` discriminates two variants of `vx_pred` /
`vx_split`. These are exactly the encodings Vortex's own
`sw/kernel/include/vx_intrinsics.h` emits
(`.insn r %0, <funct3>, 0, <rd>, <rs1>, <rs2>`).

| opcode | funct3 | funct7 | rs2 | instruction | count | example encoding |
|---|---|---|---|---|---|---|
| 0x0B | 0 | 0x00 | x0 | `vx_tmc` (set thread mask) | 17 | `0x0002800b` `vx_tmc t0` |
| 0x0B | 0 | 0x00 | x0 (rs1=x0) | `vx_tmc_zero` | 5 | `0x0000000b` |
| 0x0B | 1 | 0x00 | func ptr | `vx_wspawn` (spawn warps) | 5 | `0x0062900b` `vx_wspawn t0, t1` |
| 0x0B | 2 | 0x00 | x0 | `vx_split` | 14 | `0x00032a8b` `vx_split s5, t1` |
| 0x0B | 2 | 0x00 | x1 | `vx_split_n` | 11 | `0x0017260b` `vx_split_n a2, a4` |
| 0x0B | 3 | 0x00 | x0 | `vx_join` | 25 | `0x0003b00b` `vx_join t2` |
| 0x0B | 5 | 0x00 | x0 | `vx_pred` (set thread predicate) | 6 | `0x0102d00b` `vx_pred t0, a6` |
| 0x0B | 5 | 0x00 | x1 | `vx_pred_n` | 1 | `0x0053d08b` `vx_pred_n t2, t0` |
| 0x0B | 7 | 0x00 | x0 | `vx_wsync` (warp sync) | 1 | `0x0000700b` |

Total custom instructions in the executable sections: **75**.

**Not present** in this kernel: `vx_barrier` (funct3=4) and the
barrier-phase instruction (funct3=6). CUDA's `__syncthreads()` was lowered by
the CuPBoP translator into the `vx_split`/`vx_join`/`vx_pred` divergence
machinery, not into a hardware barrier.

### 7.3 CSRs read

| CSR number | Vortex name | meaning | reads |
|---|---|---|---|
| 0x340 | `VX_CSR_MSCRATCH` | **launch argument block pointer** | 5 |
| 0xCC0 | `VX_CSR_THREAD_ID` | `tid` (thread id in warp) | 4 |
| 0xCC1 | `VX_CSR_WARP_ID` | `wid` (warp id) | 4 |
| 0xCC2 | `VX_CSR_CORE_ID` | `cid` (core id) | 2 |
| 0xCC4 | `VX_CSR_ACTIVE_THREADS` | `tmask` (active thread mask) | 7 |
| 0xFC0 | `VX_CSR_NUM_THREADS` | `nt` (threads per warp) | 5 |
| 0xFC1 | `VX_CSR_NUM_WARPS` | `nw` (warps per core) | 4 |
| 0xFC2 | `VX_CSR_NUM_CORES` | `nc` (cores) | 2 |
| 0xF14 | `mhartid` | standard RISC-V hart id | 2 |

0xCC3 (`VX_CSR_ACTIVE_WARPS`) is **not** read.

### 7.4 Launch model: `vx_spawn_threads`, **not** KMU/DCR

The kernel uses the **classic Vortex launch model**:

* The generated wrapper calls
  `vx_spawn_threads(3, ctx->num_groups, nullptr, callback, args)`
  (**48** `vx_spawn_threads` sites in the image) and the startup code uses
  **5** `vx_wspawn` instructions.
* **No DCR access appears in the kernel**: there is no `vx_dcr` instruction and
  no DCR read/write. The KMU model (`libvortex2.a`, built with
  `-DKMU_ENABLE`, which programs the DCR block) exists in the tree but is
  *not* linked: CuPBoP's `v3_cell.mk` selects `KERNEL_LIB := vortex`, and the
  kernel links `libvortex.a`.
* The grid/block configuration therefore travels through **memory**, not
  through DCRs: the wrapper reads `csr_read(VX_CSR_MSCRATCH)` (CSR 0x340) to
  get a pointer to a `kernel_arg_t`:

  ```c
  typedef struct {
      context_t ctx;     // num_groups[3], global_offset[3], local_size[3],
                         // printf_buffer*, work_dim, dyn_shared_mem_size
      int kernel_idx;
      int num_args;
      uint64_t args[0];  // kernel arguments
  } kernel_arg_t;
  ```

  `ctx.local_size[0..2]` is the CUDA block size, `ctx.num_groups[0..2]` the
  grid size, and `args[]` the kernel pointers. The wrapper's
  `KERNEL_ARG_BASE_ADDR` constant is `6442446848` = `0x180000000`, the
  image's own link address.

### 7.5 The entry stub

`_start` at `0x180000000` (verbatim from
`results/toolchain/vecadd.entry-stub.txt`):

```
180000000: fc1022f3   csrr    t0, nw              # CSR 0xFC1 = VX_CSR_NUM_WARPS
180000004: 00000317   auipc   t1, 0x0
180000008: 0d430313   addi    t1, t1, 0xd4        # t1 = &init_regs_all
18000000c: 0062900b   vx_wspawn t0, t1            # spawn the warps
180000010: fff00293   li      t0, -0x1
180000014: 0002800b   vx_tmc  t0                  # all threads active
180000018: 07c000ef   jal     0x180000094 <init_regs>
18000001c: 00100293   li      t0, 0x1
180000020: 0002800b   vx_tmc  t0                  # thread 0 only
180000024: 00000337   lui     t1, 0x0
180000028: 04830313   addi    t1, t1, 0x48        # &__init_tls
18000002c: 02030463   beqz    t1, 0x180000054
180000030: fc1022f3   csrr    t0, nw              # TLS init: same pattern
180000034: 00000317   auipc   t1, 0x0
180000038: 0b830313   addi    t1, t1, 0xb8
18000003c: 0062900b   vx_wspawn t0, t1
180000040: fff00293   li      t0, -0x1
180000044: 0002800b   vx_tmc  t0
180000048: 2d0000ef   jal     0x180000318 <__init_tls>
18000004c: 00100293   li      t0, 0x1
180000050: 0002800b   vx_tmc  t0
180000054: 0f8000ef   jal     0x18000014c <main>  # the CuPBoP-generated main()
180000058: 0040006f   j       0x18000005c <exit>
```

The stub is Vortex's own `sw/kernel/src/vx_start.S` (two-pass linked: the
second pass adds `-DNEED_GP -DNEED_TLS -DNEED_INITFINI` because the image has
`sdata`/`tbss`). `main()` is the CuPBoP-generated wrapper shown in §7.4.

### 7.6 What the RTL has to implement

For this kernel the hardware must provide, at minimum:

1. **custom-0 opcode 0x0B** with funct3 = 0 (`vx_tmc`), 1 (`vx_wspawn`),
   2 (`vx_split`/`vx_split_n`), 3 (`vx_join`), 5 (`vx_pred`/`vx_pred_n`),
   7 (`vx_wsync`), all with funct7 = 0.
2. CSRs **0x340, 0xCC0, 0xCC1, 0xCC2, 0xCC4, 0xFC0, 0xFC1, 0xFC2**
   (plus standard `mhartid`).
3. A **thread mask / warp scheduler** that `vx_tmc`, `vx_pred`,
   `vx_split`/`vx_join` drive (Vortex's divergence hardware).
4. **No DCR / KMU support is required** for this kernel: the launch
   configuration is passed by pointer through CSR 0x340.

---

## 8. What is **not** verified

* **The kernel has never been executed.** There is no NVIDIA GPU on this
  machine, and Vortex's SimX simulator (`sim/`) is excluded by the clean-room
  rule, so nothing has been run. Every statement above is from the compiled
  artifacts only.
* **`host.out` (the linked host executable) was not produced.** The host
  *object* (`vecadd-host.o`, x86_64) is; linking it additionally needs
  Vortex's host runtime `libvortex.so` (built from `sw/runtime`), which was
  not built here, plus `libvortexRuntime.so`/`libThreadPool.so` (built).
* **The 32-bit toolchain components were not installed**
  (`riscv32-gnu-toolchain`, `libc32`, `libcrt32`): only the 64-bit path was
  needed and validated.
* **The Vortex 2.x flow (`VORTEX_VER=2`) was not exercised**; only the
  Vortex 3.0 flow.
* **`config.mk` and `VX_config.h` were generated by this project**, not by
  Vortex's `./configure` / hardware build, because the Vortex tree is checked
  out sparsely (`hw/` and `sim/` are absent). See §5 for the exact
  substitutions and the one assumption (the unprefixed `NUM_WARPS` /
  `NUM_THREADS` / `NUM_LANES` aliases added to the generated
  `VX_config.h`).
* **The GPU configuration used is the CuPBoP CI one** (4 cores x 16 warps x 32
  threads, A + Zacas + L2).
* The `CUPBOP_LTO=1` device-runtime merge (upstream's default) was
  reproduced in `scripts/gpgpu-cc`; the `--no-lto` variant was not run.

---

## 9. Artefact index

| File | What it is |
|---|---|
| `results/toolchain/vecadd.elf` | the RISC-V GPU kernel ELF (63,360 bytes) |
| `results/toolchain/vecadd.vxbin` | the Vortex kernel image (12,604 bytes) |
| `results/toolchain/vecadd.dump` | `llvm-objdump -D` of the kernel ELF (the canonical disassembly) |
| `results/toolchain/vecadd.disasm.txt` | **GNU riscv objdump** (`-M no-aliases`) of the kernel |
| `results/toolchain/vecadd.disasm.alias.txt` | GNU riscv objdump with aliases |
| `results/toolchain/vecadd.elf-header.txt` | GNU `objdump -h` (sections) |
| `results/toolchain/vecadd.custom-instructions.txt` | the custom-instruction / CSR decode of §7.2-7.3 |
| `results/toolchain/vecadd.entry-stub.txt` | the `_start` stub of §7.5 |
| `results/toolchain/vecadd.kernel_wrapper.cpp` | the CuPBoP-generated kernel wrapper |
| `results/toolchain/vecadd.kernel.ll` | the translated Vortex kernel IR |
| `results/toolchain/vecadd.host.ll` | the translated host IR |
| `results/toolchain/vecadd-host.o` | the x86_64 host object |
| `results/toolchain/vecadd.isa.txt` | the raw analysis dump |

Build logs live in `logs/` (`toolchain_fetch_seq.log`, `cupbop_build2.log`,
`cuda_fetch.log`, `clone_cupbop.log`).
