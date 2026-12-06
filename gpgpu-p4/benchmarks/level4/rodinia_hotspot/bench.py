"""Launch description for the Rodinia hotspot benchmark.

Upstream: Rodinia 3.1 cuda/hotspot/hotspot.cu, vendored byte-for-byte.  The
block size is selected through the RD_WG_SIZE_0_0 macro that the upstream
source itself honours, so no line of the .cu was changed.

BLOCK_SIZE = 8 keeps the block at 8x8 = 64 threads, inside the 128-thread
limit of the minimal configuration.  With iteration = pyramid_height = 1 the
kernel derives small_block_rows = BLOCK_SIZE - 2 = 6 and border = 1, so
blkY = blkX = -1, blkYmax = blkXmax = 6 and therefore

    validYmin = validXmin = 1
    validYmax = validXmax = BLOCK_SIZE-1 - (blkYmax - grid_rows + 1) = 6

grid_rows = grid_cols = 6 makes blockCols = blockRows = 1, so the single
block tiles the whole grid and threads tx, ty in [1, 6] write temp_dst at
index = grid_cols*(ty-1) + (tx-1), covering all 36 words exactly once.  The
threads at tx or ty = 0 / 7 never load shared memory and never satisfy the
`computed` predicate, so no uninitialised shared word is ever read.

The kernel divides in float (step/Cap, 1/Rx, 1/Ry, 1/Rz) and then evaluates
one large expression that C promotes to double because of the 2.0 literals,
so this benchmark exercises fdiv.s together with double-precision add,
subtract, multiply and both fcvt directions.  Contraction is switched off so
that the CPU golden rounds exactly once per operation.
"""

import struct

NAME = "rodinia_hotspot"
SOURCE = "rodinia_hotspot.cu"

CC_FLAGS = ["-DRD_WG_SIZE_0_0=8", "--extra", "-ffp-contract=off"]

BLOCK_SIZE = 8
GRID_ROWS = GRID_COLS = 6
PYRAMID_HEIGHT = 1
EXPAND_RATE = 2
BORDER = PYRAMID_HEIGHT * EXPAND_RATE // 2
SMALL_BLOCK = BLOCK_SIZE - PYRAMID_HEIGHT * EXPAND_RATE

BLOCK = (BLOCK_SIZE, BLOCK_SIZE, 1)
GRID = (GRID_COLS // SMALL_BLOCK, GRID_ROWS // SMALL_BLOCK, 1)

# the chip constants the upstream host uses to derive Cap/Rx/Ry/Rz/step
T_CHIP = 0.0005
CHIP_HEIGHT = 0.016
CHIP_WIDTH = 0.016
MAX_PD = 3.0e6
PRECISION = 0.001
SPEC_HEAT_SI = 1.75e6
K_SI = 100
FACTOR_CHIP = 0.5
AMB_TEMP = 80.0
TIME_ELAPSED = 0.001

# derived exactly as calculate_temp() sees them: the single block has
# bx = by = 0, so blkY = blkX = small_block * 0 - border = -border.
BLK = -BORDER
BLK_MAX = BLK + BLOCK_SIZE - 1
VALID_MIN = -BLK                                        # blkY < 0
VALID_MAX = BLOCK_SIZE - 1 - (BLK_MAX - GRID_ROWS + 1)  # blkYmax > grid_rows-1


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def _pack(vals):
    return b"".join(struct.pack("<f", v) for v in vals)


def _ints(n, mod):
    return [_f32(float((i % mod) + 1)) for i in range(n)]


def build():
    n = GRID_ROWS * GRID_COLS
    power = _ints(n, 7)
    temp = _ints(n, 5)

    # The upstream host (compute_tran_temp) derives the kernel arguments in
    # the C types of hotspot.cu.  grid_height / grid_width are float, the
    # Cap / Rx / Ry / max_slope chains are double (0.5, 1.75e6, 2.0 and
    # 3.0e6 are double literals) and round once on assignment, while
    # K_SI * grid_height * grid_width is an int-times-float chain that stays
    # in float and makes Rz a float division.
    grid_height = _f32(CHIP_HEIGHT / GRID_ROWS)
    grid_width = _f32(CHIP_WIDTH / GRID_COLS)
    Cap = _f32(FACTOR_CHIP * SPEC_HEAT_SI * T_CHIP * grid_width * grid_height)
    Rx = _f32(grid_width / (2.0 * K_SI * T_CHIP * grid_height))
    Ry = _f32(grid_height / (2.0 * K_SI * T_CHIP * grid_width))
    Rz = _f32(T_CHIP / _f32(_f32(K_SI * grid_height) * grid_width))
    max_slope = _f32(MAX_PD / (FACTOR_CHIP * T_CHIP * SPEC_HEAT_SI))
    step = _f32(PRECISION / max_slope)

    # the four float divisions the kernel itself performs
    step_div_Cap = _f32(step / Cap)
    Rx_1 = _f32(1.0 / Rx)
    Ry_1 = _f32(1.0 / Ry)
    Rz_1 = _f32(1.0 / Rz)
    amb = _f32(AMB_TEMP)

    def L(y, x):
        """temp_on_cuda[y][x]; loaded from temp_src[grid_cols*(y-1)+(x-1)]."""
        return temp[(y - 1) * GRID_COLS + (x - 1)]

    def P(y, x):
        return power[(y - 1) * GRID_COLS + (x - 1)]

    out = [0] * n
    for ty in range(BLOCK_SIZE):
        for tx in range(BLOCK_SIZE):
            # `computed` requires tx, ty in [i+1, BLOCK_SIZE-i-2] and in
            # [validmin, validmax]; with i = 0 both ranges are [1, 6].
            if not (VALID_MIN <= tx <= VALID_MAX and VALID_MIN <= ty <= VALID_MAX):
                continue
            N = max(ty - 1, VALID_MIN)
            S = min(ty + 1, VALID_MAX)
            W = max(tx - 1, VALID_MIN)
            E = min(tx + 1, VALID_MAX)
            T = L(ty, tx)
            t2 = 2.0 * T                              # double, exact
            a1 = _f32(L(S, tx) + L(N, tx)) - t2       # fadd.s, then fsub.d
            b1 = a1 * Ry_1                            # fmul.d
            a2 = _f32(L(ty, E) + L(ty, W)) - t2       # fadd.s, then fsub.d
            b2 = a2 * Rx_1                            # fmul.d
            a3 = _f32(_f32(amb - T) * Rz_1)           # fsub.s, then fmul.s
            inner = ((P(ty, tx) + b1) + b2) + a3      # three fadd.d
            res = T + (step_div_Cap * inner)          # fmul.d, then fadd.d
            out[(ty - 1) * GRID_COLS + (tx - 1)] = _f32_bits(_f32(res))

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "power", "data": _pack(power)},
            {"name": "temp_src", "data": _pack(temp)},
        ],
        "outputs": [{"name": "temp_dst", "nbytes": n * 4}],
        # calculate_temp(iteration, power, temp_src, temp_dst, grid_cols,
        #               grid_rows, border_cols, border_rows, Cap, Rx, Ry, Rz,
        #               step, time_elapsed)
        "args": [PYRAMID_HEIGHT, "power", "temp_src", "temp_dst",
                 GRID_COLS, GRID_ROWS, BORDER, BORDER,
                 _f32(Cap), _f32(Rx), _f32(Ry), _f32(Rz), _f32(step),
                 _f32(TIME_ELAPSED)],
        "golden": {"temp_dst": out},
    }
