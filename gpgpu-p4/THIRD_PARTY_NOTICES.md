# Third-Party Notices

Status: draft v1.0 (Specification Agent).

This file records the third-party components that this project **uses, links or redistributes**,
together with their attribution and license information. It is the companion of
`IP_PROVENANCE.md`; that file is the full inventory (including components that are only
planned), this file is the notice that must accompany any redistribution.

## 1. Scope

* **This repository contains no third-party GPU RTL.** The GPU RTL under `rtl/` is original
  work. The upstream Vortex hardware tree (`vortex/hw/**`) and simulator (`vortex/sim/**`) are
  deliberately **not** checked out and are not redistributed here.
* Third-party code is either (a) referenced as an **external upstream checkout** under
  `third_party/` (each keeping its own upstream `LICENSE` file and history), or (b) consumed
  as an **installed tool** that is not redistributed in this repository.
* Where a third-party source was used as a **specification** (public headers, documentation,
  configuration files), the exact file and line range is recorded in
  `docs/analysis/cupbop_abi_sources.md`.

## 2. Components redistributed with this repository

| Component | Where it lives here | License file shipped with it |
|---|---|---|
| Vortex (sparse checkout: `docs/`, `sw/`, `ci/`, `tests/`) | `third_party/vortex/` | `third_party/vortex/LICENSE` (Apache License 2.0) |
| CuPBoP_Vortex (release *Volt v1.1*) | `third_party/Volt/` (directory name may vary; upstream is `cupbop/CuPBoP_Vortex`) | `LICENSE` in the checkout root (Apache License 2.0) |

Both are Apache License 2.0 works. The upstream copyright and license headers inside every
source file are preserved, because the files are redistributed unmodified.

### 2.1 Public benchmark suites vendored under `benchmarks/level4/`

These are redistributed **with** this repository, because the RTL has to be driven by the
unmodified upstream kernels. 20 of the 26 vendored source files are byte-identical to the
pinned upstream commits; the six that differ are documented line by line in
`benchmarks/level4/SOURCES.md`.

| Component | Where it lives here | Upstream | Branch @ commit | License |
|---|---|---|---|---|
| Rodinia 3.1 (CUDA) | `benchmarks/level4/rodinia_*/` | `github.com/yuhc/gpu-rodinia` | `master` @ `9c10d3ea16ddba2ba057cc3951a9efc4c2cc18a4` | University of Virginia BSD-style |
| PolyBench/GPU 1.0 | `benchmarks/level4/polybench_*/`, `benchmarks/level4/polybench_common/` | `github.com/cavazos-lab/PolyBench-ACC` (`CUDA/`) | `master` @ `70ea4ca9047dc4ec9c3ca79b4c91b3b2cc1510e7` | BSD-3-Clause (Univ. of Delaware) + PolyBench (OSU) |
| Hetero-Mark | `benchmarks/level4/heteromark_*/` | `github.com/NUCAR-DEV/Hetero-Mark` | `Develop` @ `aa685e02705f4be380cba215c6df10b42262a9cd` | MIT-style (Northeastern Univ. NUCAR) |
| NVIDIA CUDA Samples | `benchmarks/level4/cudasamples_*/` | `github.com/NVIDIA/cuda-samples` | `master` @ `0ec046d5e99d7214cc8e9fbac2cc1e66f3019878` | BSD-3-Clause (NVIDIA), refers to the CUDA EULA |

License texts are shipped twice: next to the code (`benchmarks/level4/<suite>/LICENSE`) and
collected in `licenses/level4/`.

## 3. Components consumed as tools (not redistributed here)

| Component | License (SPDX, as stated by upstream) | Verification |
|---|---|---|
| LLVM / Vortex LLVM fork | `Apache-2.0 WITH LLVM-exception` | verified from the upstream file headers |
| RISC-V GNU toolchain (GCC, binutils) | `GPL-3.0-or-later WITH GCC-exception-3.1` | to verify against the pinned artifact |
| Newlib | `BSD-3-Clause` | to verify |
| PoCL (Vortex fork) | to verify against the pinned artifact | to verify |
| CuPBoP | `Apache-2.0` | to verify against the pinned artifact |
| Verilator | `LGPL-3.0-or-later` or `BSD-3-Clause` (dual) | to verify |
| Yosys | `ISC` | to verify |
| OpenROAD / OpenSTA / ORFS | `BSD-3-Clause` | to verify |
| AMD/Xilinx Vivado, Vitis and vendor IP | proprietary AMD EULA | to verify |
| NVIDIA CUDA headers | proprietary NVIDIA CUDA Toolkit EULA | to verify |
| ASAP7 / sky130 / Nangate45 PDKs | per-PDK terms (to verify) | to verify |

## 4. Required attribution text

The following notice must accompany any redistribution of this repository (or of a binary built
from it) that includes the components listed in section 2:

```
This product includes software developed by the Vortex project (Apache License 2.0):
  Copyright (c) 2019-2023 Vortex contributors
  https://github.com/vortexgpgpu/vortex
  Licensed under the Apache License, Version 2.0 (the "License");
  you may not use these files except in compliance with the License.
  You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0

This product includes software developed by the CuPBoP_Vortex project (Apache License 2.0):
  Copyright (c) the CuPBoP / CuPBoP_Vortex contributors
  https://github.com/cupbop/CuPBoP_Vortex
  Licensed under the Apache License, Version 2.0 (the "License");
  you may not use these files except in compliance with the License.
  You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
```

The full license texts are shipped with the components themselves in `third_party/` and must be
copied into `licenses/` before the first release (project spec section 2).

```
This product includes benchmark software developed by the Rodinia project:
  Copyright (c) 2008-2011 University of Virginia
  https://github.com/yuhc/gpu-rodinia
  Redistribution and use in source and binary forms, with or without modification,
  are permitted provided that the conditions in licenses/level4/rodinia-LICENSE are met.

This product includes software developed by the PolyBench/ACC project:
  Copyright (C) 2013-2016 University of Delaware.
  https://github.com/cavazos-lab/PolyBench-ACC
  Licensed under the BSD 3-Clause License; see licenses/level4/polybench-acc-LICENSE.
  PolyBench/ACC is based on PolyBench (Ohio State University); its terms are
  reproduced in the same file.

This product includes software developed by the Hetero-Mark project:
  Copyright (c) 2024 Northeastern University, NUCAR Group
  https://github.com/NUCAR-DEV/Hetero-Mark
  Licensed under the MIT-style terms in licenses/level4/heteromark-LICENSE.

This product includes software developed by NVIDIA Corporation:
  Copyright (c) 2022, NVIDIA CORPORATION. All rights reserved.
  https://github.com/NVIDIA/cuda-samples
  Licensed under the BSD 3-Clause License; see licenses/level4/cuda-samples-LICENSE.
  For additional information on the license terms, see the CUDA EULA at
  https://docs.nvidia.com/cuda/eula/index.html
```

## 5. Component-level notices

* FPGA vendor IP and tool notices: `fpga/xilinx/THIRD_PARTY_NOTICES.md` (maintained by the
  FPGA workstream).
* Toolchain and runtime notices: to be added under `licenses/` by the compliance workstream.

## 6. No legal conclusions

This file records **factual** attribution and license identifiers copied from the upstream
projects' own `LICENSE` files and source headers. It is **not** legal advice and does not
assert that any particular distribution is permitted; the compliance agent must confirm the
terms of each component (especially the CUDA headers, the AMD EULA and the PDK licences)
before the project is released.
