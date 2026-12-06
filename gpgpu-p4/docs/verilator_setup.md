# Verilator installation (project-local, no sudo)

How this project obtains a **working, reproducible Verilator** on the shared
EDA server, and exactly how the installation was verified.  Every command and
every output quoted below was executed on the server; nothing is estimated.

* EDA server: shared build host (96 cores, shared, load
  55-65 during the measurements)
* Install prefix: `$HOME/tools/verilator-5.046`
* Version: `Verilator 5.046 2026-02-28 rev conda-forge build 0`
* Reproduced by: `scripts/setup_verilator.sh` (idempotent)
* Smoke test: `sim/verilator/smoke/`

## 1. Why a project-local install

Measured on the host before doing anything:

| fact | how it was checked |
|------|--------------------|
| no Verilator on PATH | `command -v verilator` -> not found |
| no `flex`/`bison`/`autoconf`/`automake` | `command -v` for each -> not found |
| no `conda`/`mamba` | `command -v conda mamba` -> not found |
| host toolchain present | `gcc`/`g++` 11.4.0, `make` 4.3, `cmake`, `git`, `python3` 3.10.12, `pip3`, `curl`, `wget`, `tar`, `xz`, `perl` 5.34.0 |

## 2. Source of the installation

Prebuilt binaries from the **conda-forge** channel.  A `.conda` file is an
ordinary zip containing a zstd-compressed tarball, so it can be unpacked with
`curl` + `unzip` + `tar --zstd` - **no conda/mamba required**.

Canonical base URL:

```text
https://conda.anaconda.org/conda-forge/linux-64
```

Mirror that actually works from this host (`conda.anaconda.org` does not
resolve here; the mirror is a byte-identical conda-forge copy and the sha256
below proves the payload is the canonical one):

```text
https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64
```

Pinned artifacts (sha256 verified by `scripts/setup_verilator.sh` before
anything is unpacked):

| file | version | sha256 | bytes |
|------|---------|--------|-------|
| `verilator-5.046-h10c590a_0.conda` | 5.046 | `150d506f2cbf40475451ebad33892e2e2ed2efe745e5bb7397e7722afbc30d55` | 4833633 |
| `libstdcxx-16.2.0-h934c35e_4.conda` | 16.2.0 | `40b792b0186c1e8859280a1f6f19a54fc50a11b32724fc7b637009c1a9bd302b` | 6613148 |
| `libgcc-16.2.0-ha9f2e26_4.conda` | 16.2.0 | `24090e675d34403b4ee1cd4372d8f6c0937da7ecfd66a19a57cac2ed0f4ea793` | 1058083 |

### 2.1 Why the two runtime packages are needed

The conda-forge `verilator_bin` is compiled with conda-forge GCC 14.3 and
links `libstdc++.so.6`.  The host has GCC 11.4's libstdc++ (max
`GLIBCXX_3.4.30`) and the binary **segfaults immediately**:

```text
$ /tmp/vdl/ex/pkg/bin/verilator_bin --version
Segmentation fault      (core dumped)
rc=139

$ /tmp/vdl/ex/pkg/bin/verilator --version
%Error: Verilator internal fault, sorry. Suggest trying --debug --gdbbt
%Error: Command Failed ulimit -s unlimited 2>/dev/null; exec .../verilator_bin --version
```

Unpacking conda-forge's `libstdcxx` 16.2.0 and `libgcc` next to the binary
fixes it.  `verilator_bin` carries `DT_RPATH = $ORIGIN/../lib`, so the
libraries are found without any `LD_LIBRARY_PATH` fiddling:

```text
$ LD_LIBRARY_PATH=<prefix>/lib .../verilator_bin --version
Verilator 5.046 2026-02-28 rev conda-forge build 0
rc=0
```

### 2.2 Why `verilated.mk` has to be patched

The conda package bakes the *build machine's* toolchain into
`share/verilator/include/verilated.mk`:

```make
AR = x86_64-conda-linux-gnu-ar
CXX = /home/conda/feedstock_root/build_artifacts/verilator-packages_.../bin/x86_64-conda-linux-gnu-c++
LINK = /home/conda/feedstock_root/build_artifacts/verilator-packages_.../bin/x86_64-conda-linux-gnu-c++
```

That path does not exist here, so `verilator --build` failed with:

```text
make: /home/conda/feedstock_root/.../x86_64-conda-linux-gnu-c++: No such file or directory
make: *** [Vcounter4.mk:63: sim_main.o] Error 127
```

`scripts/setup_verilator.sh` rewrites those three lines to the host
toolchain (`CXX = g++`, `LINK = $(CXX)`, `AR = ar`) and fixes the
`prefix=` field of `lib/pkgconfig/verilator.pc`.  The patch is part of the
installation: **do not overwrite `share/verilator/include/verilated.mk` with
the pristine copy from the package.**

## 3. Installing

```bash
export PATH=$HOME/tools/verilator-5.046/bin:$PATH
bash scripts/setup_verilator.sh
```

Environment knobs:

| variable | default | meaning |
|----------|---------|---------|
| `VERILATOR_PREFIX` | `$HOME/tools/verilator-5.046` | install prefix |
| `VERILATOR_MIRROR` | built-in mirror list | conda-forge base URL to use |
| `CACHE_DIR` | `$HOME/.cache/gpgpu/verilator-5.046` | download cache (survives reinstalls) |
| `VERILATOR_CXX` | `g++` | C++ compiler used for Verilated models |
| `VERILATOR_AR` | `ar` | archiver used for Verilated models |
| `FORCE` | `0` | `1` reinstalls even when a working install exists |

The script is idempotent: a second run detects the working installation and
exits without touching anything.

```text
$ VERILATOR_PREFIX=$HOME/tools/verilator-5.046 bash scripts/setup_verilator.sh
[setup_verilator] Verilator already installed and working in $HOME/tools/verilator-5.046
Verilator 5.046 2026-02-28 rev conda-forge build 0
[setup_verilator] nothing to do (use FORCE=1 to reinstall)
```

A fresh install prints:

```text
[setup_verilator] downloading verilator-5.046-h10c590a_0.conda from https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64
[setup_verilator] downloaded verilator-5.046-h10c590a_0.conda (sha256 ok)
[setup_verilator] downloading libstdcxx-16.2.0-h934c35e_4.conda from https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64
[setup_verilator] downloaded libstdcxx-16.2.0-h934c35e_4.conda (sha256 ok)
[setup_verilator] downloading libgcc-16.2.0-ha9f2e26_4.conda from https://mirrors.tuna.tsinghua.edu.cn/anaconda/cloud/conda-forge/linux-64
[setup_verilator] downloaded libgcc-16.2.0-ha9f2e26_4.conda (sha256 ok)
[setup_verilator] unpacking verilator-5.046-h10c590a_0.conda
[setup_verilator] unpacking libstdcxx-16.2.0-h934c35e_4.conda and libgcc-16.2.0-ha9f2e26_4.conda
[setup_verilator] patched verilated.mk to use CXX=g++ AR=ar
[setup_verilator] patched lib/pkgconfig/verilator.pc prefix
Verilator 5.046 2026-02-28 rev conda-forge build 0
[setup_verilator] Verilator installed successfully:
[setup_verilator]   prefix        : $HOME/tools/verilator-5.046
[setup_verilator]   version       : Verilator 5.046 2026-02-28 rev conda-forge build 0
```

Resulting layout (42 MB):

```text
$HOME/tools/verilator-5.046/
├── bin/        verilator (perl wrapper), verilator_bin, verilator_coverage, ...
├── lib/        libstdc++.so.6, libgcc_s.so.1 (conda-forge runtime), pkgconfig/
├── share/verilator/   include/, examples/, bin/, verilator-config.cmake
├── man/man1/
├── info/       conda package metadata + licenses
└── VERILATOR_INSTALL_INFO.txt
```

## 4. Using it: PATH and VERILATOR_ROOT

```bash
export PATH=$HOME/tools/verilator-5.046/bin:$PATH
verilator --version
# -> Verilator 5.046 2026-02-28 rev conda-forge build 0
```

`VERILATOR_ROOT` is **auto-detected** by the `verilator` wrapper from its own
location (`realpath(<prefix>/../share/verilator)`), so the normal case is to
leave it unset.  If you export it, it must be *exactly* that path, otherwise
the wrapper refuses to run:

```text
$ VERILATOR_ROOT=$HOME/tools/verilator-5.046 verilator --version
%Error: verilator: VERILATOR_ROOT is set to inconsistent path. Suggest leaving it unset.
%Error: VERILATOR_ROOT=$HOME/tools/verilator-5.046
rc=1

$ VERILATOR_ROOT=$HOME/tools/verilator-5.046/share/verilator verilator --version
Verilator 5.046 2026-02-28 rev conda-forge build 0
rc=0
```

Do **not** add `<prefix>/lib` to `LD_LIBRARY_PATH`: `verilator_bin` already
finds its own runtime through `DT_RPATH`, and putting conda's libstdc++ 16 on
the global search path would silently change the runtime of every other
program in the job.

The other project scripts in this repository take the binary from the
environment, e.g. `scripts/lint_rtl.sh`:

```bash
VERILATOR=$HOME/tools/verilator-5.046/bin/verilator scripts/lint_rtl.sh minimal
```

## 5. Smoke test (compiles and runs a real C++ model)

Files:

| file | role |
|------|------|
| `sim/verilator/smoke/counter4.sv` | 4-bit up-counter with async reset and enable |
| `sim/verilator/smoke/sim_main.cpp` | C++ testbench, checks the expected count sequence |
| `sim/verilator/smoke/run.sh` | `verilator --cc --exe --build` + run |

Run it:

```bash
export PATH=$HOME/tools/verilator-5.046/bin:$PATH
bash sim/verilator/smoke/run.sh          # JOBS=4 by default
```

Actual output of the run that validated this installation (build output
elided, the `g++` lines were the real ones):

```text
== verilator version ==
Verilator 5.046 2026-02-28 rev conda-forge build 0

== verilating + building (jobs=4) ==
make: Entering directory '/tmp/vsetup/sim/verilator/smoke/build'
g++  -I.  -MMD -I$HOME/tools/verilator-5.046/share/verilator/include ... -c -o sim_main.o /tmp/vsetup/sim/verilator/smoke/sim_main.cpp
g++ -Os  -I.  -MMD -I$HOME/tools/verilator-5.046/share/verilator/include ... -c -o verilated.o $HOME/tools/verilator-5.046/share/verilator/include/verilated.cpp
g++ -Os  -I.  -MMD -I$HOME/tools/verilator-5.046/share/verilator/include ... -c -o verilated_threads.o $HOME/tools/verilator-5.046/share/verilator/include/verilated_threads.cpp
python3 $HOME/tools/verilator-5.046/share/verilator/bin/verilator_includer -DVL_INCLUDE_OPT=include Vcounter4.cpp ... > Vcounter4__ALL.cpp
g++ -Os  -I.  -MMD -I$HOME/tools/verilator-5.046/share/verilator/include ... -c -o Vcounter4__ALL.o Vcounter4__ALL.cpp
g++    sim_main.o verilated.o verilated_threads.o Vcounter4__ALL.a    -pthread -lpthread -latomic   -o smoke_counter4
- V e r i l a t i o n   R e p o r t: Verilator 5.046 2026-02-28 rev conda-forge build 0
- Verilator: Built from 0.031 MB sources in 2 modules, into 0.020 MB in 5 C++ files needing 0.000 MB
- Verilator: Walltime 5.758 s (elab=0.000, cvt=0.023, bld=5.672); cpu 0.016 s on 4 threads; allocated 350.418 MB

== running /tmp/vsetup/sim/verilator/smoke/build/smoke_counter4 ==
ok   step 0: count=0
ok   step 1: count=0
ok   step 2: count=1
ok   step 3: count=2
ok   step 4: count=3
ok   step 5: count=4
ok   step 6: count=5
ok   step 7: count=6
ok   step 8: count=7
ok   step 9: count=8
ok   step 10: count=9
ok   step 11: count=10
ok   step 12: count=11
ok   step 13: count=12
ok   step 14: count=13
ok   step 15: count=14
ok   step 16: count=15
ok   step 17: count=0
ok   step 18: count=1
SMOKE TEST PASSED
```

The model is a real compiled executable (`build/smoke_counter4`), not a lint
run: `--cc` generates C++, `--build` compiles and links it with the host
`g++ 11.4.0`, and the resulting binary checks the counter sequence
(reset, hold, count 1..15, wrap to 0, count to 1).

The build directory `sim/verilator/smoke/build/` is ignored by git (the
repository `.gitignore` already ignores `build/`).

## 6. Known limitations

* `share/verilator/include/verilated.mk` is patched at install time (section
  2.2).  Re-installing with `FORCE=1` re-applies the patch; copying the
  pristine file from the package over it breaks `--build`.
* `CFG_CXX_VERSION` inside `verilated.mk` still reports the conda-forge
  compiler (`x86_64-conda-linux-gnu-c++ (conda-forge gcc 14.3.0-18) 14.3.0`).
  The makefile documents this variable as unused for the model build, but it
  is misleading when reading the file.
* The Verilated model is compiled by the **host** compiler (g++ 11.4, C++17
  default).  Verilator's `--timing` support needs C++20/coroutines; add
  `-CFLAGS "-std=c++20"` if it is ever switched on.
* conda-forge's *current* channel now ships Verilator 5.054; this project pins
  5.046 (same version as the RTL flow expects).  Bumping the version means
  updating `VERILATOR_PKG` / `VERILATOR_SHA256` in the setup script.
* `bin/verilator_coverage_bin_dbg` is the debug build from the conda package;
  full debug symbols need the separate `verilator-debug` conda package.
* The install is 42 MB and lives in `$HOME`; the download cache
  (`$HOME/.cache/gpgpu/verilator-5.046`, ~12 MB) keeps the `.conda` files,
  so a reinstall works offline.

## 7. Notes for the shared, sudo-less server

* No `sudo` is used anywhere; nothing outside `$HOME` is written.
* The setup script refuses unsafe prefixes (`/`, `$HOME`, empty) .
* The host is heavily loaded (load average 55-65 on 96 cores).  Always cap the
  build parallelism: the smoke test uses `-j 4` (`JOBS=4`), and
  `scripts/setup_verilator.sh` never compiles anything itself.
* Put large build artefacts in `/tmp` (158 GB free on the root volume) rather
  than in `$HOME`, and keep per-job scratch directories separate.
* Each agent should use its own clone/work tree; this installation is
  read-mostly and safe to share, but a `FORCE=1` reinstall rewrites the
  prefix, so do not run it while another job is using the prefix.

## 8. Fallback if the download is impossible

Use an existing Verilator 5.046 installation by adding its bin directory to PATH.

A third option, if a source build is ever required, is
`https://github.com/verilator/verilator` (tag `v5.046`); it needs
`flex`/`bison`/`autoconf`, which are **not** on the host PATH - but the
same conda-forge trick works for them (`flex`/`bison`/`autoconf` are
conda-forge packages too).  That route was not needed here.
