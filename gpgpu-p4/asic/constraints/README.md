# Timing constraints

Project spec section 16 requires real, explainable SDC constraints.

```text
asic/constraints/
├── gpu_top.sdc             technology independent skeleton
└── README.md
```

The platform specific copies live with the flow templates:

```text
asic/openroad/nangate45/constraint.sdc   time unit = 1 ns, load unit = 1 fF
asic/openroad/asap7/constraint.sdc       time unit = 1 ps, load unit = 1 fF
```

## What every constraint file sets

| constraint                    | why                                                |
|-------------------------------|----------------------------------------------------|
| `create_clock`                | the single clock domain of the GPU top             |
| `create_clock` (virtual)      | reference for the primary IO paths                 |
| `set_input_delay`             | budget for the paths that enter through the pads   |
| `set_output_delay`            | budget for the paths that leave through the pads  |
| `set_clock_uncertainty`       | CTS skew plus margin, setup and hold               |
| `set_clock_transition`        | transition assumed on the clock network            |
| `set_max_transition`          | signal transition limit                            |
| `set_max_capacitance`         | net capacitance limit                              |
| `set_max_fanout`              | net fanout limit                                   |

The clock period can be overridden without editing the file:

```bash
make ... CLOCK_PERIOD=2.0
```

which sets `GPGPU_CLK_PERIOD` in the environment of the OpenROAD run.  The
constraint file reads it, and `asic/openroad/run_orfs.sh` derives the
synthesis delay target from the same value, so that synthesis and STA always
agree.  This is what the clock period sweep of spec section 16 uses.

## Rules that are deliberately not relaxed

* No `set_false_path` and no `set_multicycle_path` is declared.  Every path
  of the current GPU RTL is a real path that has to meet the target, and
  relaxing it would hide a timing problem instead of solving it.
* The uncertainty is the same before and after clock tree synthesis, so that
  the pre-CTS and post-CTS numbers are comparable.
* The clock is not declared as a generated clock: the GPU RTL has one clock
  domain, and every additional domain has to be declared and CDC verified.
