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
