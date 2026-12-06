/* Copyright (c) 2026 Independent GPGPU Project
 *
 * gpgpu_board_test.c -- run one prepared board test end to end.
 *
 * The program takes the artefact directory produced by
 * "python3 tools/host/gpgpu_host.py prepare" (image.hex, program.sparse,
 * regions.map, launch.args) and drives the card:
 *
 *   1. load the flat image into aperture 0 and the sparse kernel image into
 *      aperture 1 (the two apertures are the ones of the fixed register map),
 *   2. program the DCRs exactly like sim/verilator/tb/gpu_tb.sv does,
 *   3. launch, poll until the GPU is no longer busy,
 *   4. read the result window back through the host window,
 *   5. compare it against the CPU golden and print one result line.
 *
 * IMPORTANT: the Alveo V80 was NOT flashed in this phase, so this program has
 * never been executed against real hardware.  With "--backend sim" it runs
 * against an in-process model of the register block and of the device memory.
 * That model executes no kernel, so a sim run exercises the host code paths
 * only; it says nothing whatsoever about the RTL and it is not a board level
 * verification.
 */

#include "gpgpu_fpga_host.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define MAX_ARGS      64
#define RUN_WORDS     4096u          /* words per bulk transfer            */
#define MAX_REGION_BYTES (16u * 1024u * 1024u)

/* The PMU event indices of rtl/top/gpu_top.sv.  The sim backend of
 * gpgpu_fpga_host.c counts a different set of things under its own indices,
 * so the names are only printed for the two backends that talk to the card. */
#define PMU_EVENT_COUNT 16u
#define PMU_CYCLES      0u
#define PMU_MEM_READ    13u
#define PMU_MEM_WRITE   14u

static const char *const pmu_names[PMU_EVENT_COUNT] = {
    "cycles",    "idle",      "warp_occ",  "l1i_hit",
    "l1i_miss",  "l1d_hit",   "l1d_miss",  "l1_inv",
    "l1_fill",   "l2_hit",    "l2_miss",   "l2_fill",
    "l2_store",  "mem_read",  "mem_write", "bypass"
};

typedef struct {
    char key[64];
    char value[512];
} launch_arg_t;

typedef struct {
    char dir[1024];

    gpgpu_backend_t backend;
    const char *mem_dev;
    const char *bar;
    uint64_t bar_offset;
    uint64_t bar_length;
    const char *bar_res;
    const char *dma_dev;
    uint64_t dma_base;
    uint64_t dma_chunk;
    double   clock_mhz;
    uint64_t ap0_base;
    uint64_t ap1_base;
    uint64_t ap2_base;
    uint64_t ap0_bytes;
    uint64_t ap1_bytes;
    uint64_t ap2_bytes;
    uint32_t timeout_ms;
    const char *golden;
    int         load_golden;
    int         write_dumps;
    const char *dump_dir;
    const char *name;
} options_t;

/* ------------------------------------------------------------------ */
/* small helpers                                                      */
/* ------------------------------------------------------------------ */

static void usage(const char *argv0)
{
    printf("usage: %s <artefact-dir> [options]\n"
           "\n"
           "  --backend sim|mmio|qdma backend to use (default: sim)\n"
           "  --golden FILE           expected result window (hex words)\n"
           "  --load-golden           sim only: pre-load the golden into the\n"
           "                          result window, so that the read back and\n"
           "                          the comparison path can be exercised\n"
           "                          (the model executes no kernel)\n"
           "  --mem-dev PATH          mmio: device node (default /dev/mem)\n"
           "  --bar BDF               mmio: PCI BDF of the register BAR\n"
           "  --bar-offset HEX        mmio: register block offset in the BAR\n"
           "  --bar-length HEX        mmio: bytes to map\n"
           "  --bar-res PATH          qdma: sysfs BAR file of PF1\n"
           "                          (default " GPGPU_DEFAULT_BAR_RES ")\n"
           "  --dma-dev PATH          qdma: QDMA character device\n"
           "                          (default " GPGPU_DEFAULT_DMA_DEV ")\n"
           "  --dma-base HEX          qdma: AXI address of physical memory 0\n"
           "                          (default 0x4000000000)\n"
           "  --dma-chunk HEX         qdma: bytes per read()/write()\n"
           "  --clock-mhz N           GPU clock, used to turn the PMU cycle count\n"
           "                          into a time (default 20)\n"
           "                          (default 20)\n"
           "  --ap0-base HEX          aperture 0 base (default 0)\n"
           "  --ap1-base HEX          aperture 1 base (default 0x180000000)\n"
           "  --ap2-base HEX          aperture 2 base (default 0xffd80000)\n"
           "  --ap0-bytes HEX         sim only: model aperture 0 size\n"
           "  --ap1-bytes HEX         sim only: model aperture 1 size\n"
           "  --ap2-bytes HEX         sim only: model aperture 2 size\n"
           "  --timeout-ms N          completion timeout (default 10000)\n"
           "  --dump-dir DIR          where to write out.rtl / exit.rtl\n"
           "                          (default: the artefact directory)\n"
           "  --no-dumps              do not write out.rtl / exit.rtl\n"
           "  --name NAME             name used in the result line\n",
           argv0);
}

static int parse_u64(const char *s, uint64_t *out)
{
    char *end = NULL;
    unsigned long long v;

    if (s == NULL || *s == '\0') {
        return -1;
    }
    v = strtoull(s, &end, 0);
    if (end == s || (end != NULL && *end != '\0')) {
        return -1;
    }
    *out = (uint64_t)v;
    return 0;
}

static int parse_hex64(const char *s, uint64_t *out)
{
    char *end = NULL;
    unsigned long long v;

    if (s == NULL || *s == '\0') {
        return -1;
    }
    if (s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) {
        s += 2;
    }
    v = strtoull(s, &end, 16);
    if (end == s || (end != NULL && *end != '\0')) {
        return -1;
    }
    *out = (uint64_t)v;
    return 0;
}

static const char *base_name(const char *path)
{
    const char *slash = strrchr(path, '/');

    if (slash == NULL) {
        slash = strrchr(path, '\\');
    }
    return (slash != NULL) ? slash + 1 : path;
}

static int file_exists(const char *path)
{
    FILE *fh = fopen(path, "rb");

    if (fh == NULL) {
        return 0;
    }
    fclose(fh);
    return 1;
}

/* ------------------------------------------------------------------ */
/* launch.args                                                        */
/* ------------------------------------------------------------------ */

typedef struct {
    launch_arg_t items[MAX_ARGS];
    int count;
} arg_table_t;

static int arg_get(const arg_table_t *tbl, const char *key, const char **value)
{
    int i;

    for (i = 0; i < tbl->count; i++) {
        if (strcmp(tbl->items[i].key, key) == 0) {
            *value = tbl->items[i].value;
            return 0;
        }
    }
    return -1;
}

static int arg_get_u64(const arg_table_t *tbl, const char *key, uint64_t *out)
{
    const char *value = NULL;

    if (arg_get(tbl, key, &value) != 0) {
        return -1;
    }
    return parse_u64(value, out);
}

static int load_launch_args(const char *path, arg_table_t *tbl)
{
    FILE *fh;
    char line[1024];

    memset(tbl, 0, sizeof(*tbl));
    fh = fopen(path, "r");
    if (fh == NULL) {
        fprintf(stderr, "cannot open %s\n", path);
        return -1;
    }
    while (fgets(line, (int)sizeof(line), fh) != NULL) {
        char *p = line;
        char *eq;
        size_t len;

        while (*p == ' ' || *p == '\t') {
            p++;
        }
        len = strlen(p);
        while (len > 0u && (p[len - 1u] == '\n' || p[len - 1u] == '\r')) {
            p[--len] = '\0';
        }
        if (len == 0u) {
            continue;
        }
        if (*p == '+') {
            p++;
        }
        eq = strchr(p, '=');
        if (eq == NULL) {
            continue;
        }
        *eq = '\0';
        if (tbl->count >= MAX_ARGS) {
            fprintf(stderr, "%s: too many arguments\n", path);
            fclose(fh);
            return -1;
        }
        snprintf(tbl->items[tbl->count].key, sizeof(tbl->items[0].key), "%s", p);
        snprintf(tbl->items[tbl->count].value, sizeof(tbl->items[0].value), "%s",
                 eq + 1);
        tbl->count++;
    }
    fclose(fh);
    return 0;
}

/* ------------------------------------------------------------------ */
/* artefact loading                                                   */
/* ------------------------------------------------------------------ */

/* ------------------------------------------------------------------ */
/* transfer timing                                                    */
/* ------------------------------------------------------------------ */

static uint64_t g_h2c_bytes = 0;
static uint64_t g_c2h_bytes = 0;
static double   g_h2c_ms = 0.0;
static double   g_c2h_ms = 0.0;

static double now_ms(void)
{
    struct timespec ts;

    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 0.0;
    }
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1.0e6;
}

static int timed_h2c(gpgpu_fpga_t *dev, uint64_t addr, const void *src, size_t bytes)
{
    double t0 = now_ms();
    int rc = gpgpu_fpga_h2c(dev, addr, src, bytes);

    g_h2c_ms += now_ms() - t0;
    if (rc == GPGPU_OK) {
        g_h2c_bytes += (uint64_t)bytes;
    }
    return rc;
}

static int timed_c2h(gpgpu_fpga_t *dev, void *dst, uint64_t addr, size_t bytes)
{
    double t0 = now_ms();
    int rc = gpgpu_fpga_c2h(dev, dst, addr, bytes);

    g_c2h_ms += now_ms() - t0;
    if (rc == GPGPU_OK) {
        g_c2h_bytes += (uint64_t)bytes;
    }
    return rc;
}

/* A run of words that are contiguous in the GPU address space. */
typedef struct {
    uint64_t addr;
    uint32_t words[RUN_WORDS];
    size_t   count;
} word_run_t;

static int run_flush(gpgpu_fpga_t *dev, word_run_t *run)
{
    int rc;

    if (run->count == 0u) {
        return GPGPU_OK;
    }
    rc = timed_h2c(dev, run->addr, run->words, run->count * 4u);
    run->count = 0u;
    return rc;
}

static int run_push(gpgpu_fpga_t *dev, word_run_t *run, uint64_t addr, uint32_t word)
{
    int rc;

    if (run->count > 0u && run->addr + (uint64_t)run->count * 4u != addr) {
        rc = run_flush(dev, run);
        if (rc != GPGPU_OK) {
            return rc;
        }
    }
    if (run->count == 0u) {
        run->addr = addr;
    }
    run->words[run->count++] = word;
    if (run->count == RUN_WORDS) {
        rc = run_flush(dev, run);
        if (rc != GPGPU_OK) {
            return rc;
        }
    }
    return GPGPU_OK;
}

/* image.hex: "@<word index>" followed by 32 bit words. */
static int load_flat_image(gpgpu_fpga_t *dev, const char *path, uint64_t *words_out)
{
    FILE *fh;
    char line[256];
    word_run_t run;
    uint64_t next_addr = 0;
    int have_addr = 0;
    uint64_t total = 0;

    memset(&run, 0, sizeof(run));
    fh = fopen(path, "r");
    if (fh == NULL) {
        fprintf(stderr, "cannot open %s\n", path);
        return GPGPU_ERR_NOTFOUND;
    }
    while (fgets(line, (int)sizeof(line), fh) != NULL) {
        char *p = line;
        char *end = NULL;
        unsigned long long v;

        while (*p == ' ' || *p == '\t') {
            p++;
        }
        if (*p == '\0' || *p == '\n' || *p == '\r' || *p == '/' || *p == '#') {
            continue;
        }
        if (*p == '@') {
            unsigned long long idx;

            idx = strtoull(p + 1, &end, 16);
            if (end == p + 1) {
                fprintf(stderr, "%s: malformed address directive\n", path);
                fclose(fh);
                return GPGPU_ERR_FORMAT;
            }
            next_addr = (uint64_t)idx * 4u;
            have_addr = 1;
            continue;
        }
        v = strtoull(p, &end, 16);
        if (end == p) {
            fprintf(stderr, "%s: malformed word\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        if (!have_addr) {
            fprintf(stderr, "%s: a word appears before the first @address\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        {
            int rc = run_push(dev, &run, next_addr, (uint32_t)v);
            if (rc != GPGPU_OK) {
                fclose(fh);
                return rc;
            }
        }
        next_addr += 4u;
        total++;
    }
    fclose(fh);
    {
        int rc = run_flush(dev, &run);
        if (rc != GPGPU_OK) {
            return rc;
        }
    }
    if (words_out != NULL) {
        *words_out = total;
    }
    return GPGPU_OK;
}

/* program.sparse: "<64 bit address> <32 bit word>" per line. */
static int load_sparse_image(gpgpu_fpga_t *dev, const char *path, uint64_t *words_out)
{
    FILE *fh;
    char line[256];
    word_run_t run;
    uint64_t total = 0;

    memset(&run, 0, sizeof(run));
    fh = fopen(path, "r");
    if (fh == NULL) {
        fprintf(stderr, "cannot open %s\n", path);
        return GPGPU_ERR_NOTFOUND;
    }
    while (fgets(line, (int)sizeof(line), fh) != NULL) {
        char *p = line;
        char *end = NULL;
        unsigned long long addr, data;

        while (*p == ' ' || *p == '\t') {
            p++;
        }
        if (*p == '\0' || *p == '\n' || *p == '\r') {
            continue;
        }
        addr = strtoull(p, &end, 16);
        if (end == p) {
            fprintf(stderr, "%s: malformed sparse record\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        p = end;
        while (*p == ' ' || *p == '\t') {
            p++;
        }
        data = strtoull(p, &end, 16);
        if (end == p) {
            fprintf(stderr, "%s: malformed sparse record\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        {
            int rc = run_push(dev, &run, (uint64_t)addr, (uint32_t)data);
            if (rc != GPGPU_OK) {
                fclose(fh);
                return rc;
            }
        }
        total++;
    }
    fclose(fh);
    {
        int rc = run_flush(dev, &run);
        if (rc != GPGPU_OK) {
            return rc;
        }
    }
    if (words_out != NULL) {
        *words_out = total;
    }
    return GPGPU_OK;
}

/* regions.map: "<hex address> <decimal byte count>"; the testbench maps and
 * zeroes these pages before the kernel starts. */
static int load_regions(gpgpu_fpga_t *dev, const char *path, int do_zero)
{
    FILE *fh;
    char line[256];
    uint32_t zeros[RUN_WORDS];

    memset(zeros, 0, sizeof(zeros));
    fh = fopen(path, "r");
    if (fh == NULL) {
        fprintf(stderr, "cannot open %s\n", path);
        return GPGPU_ERR_NOTFOUND;
    }
    while (fgets(line, (int)sizeof(line), fh) != NULL) {
        char *p = line;
        char *end = NULL;
        unsigned long long addr, bytes;
        uint64_t done = 0;

        while (*p == ' ' || *p == '\t') {
            p++;
        }
        if (*p == '\0' || *p == '\n' || *p == '\r') {
            continue;
        }
        addr = strtoull(p, &end, 16);
        if (end == p) {
            fprintf(stderr, "%s: malformed region record\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        p = end;
        while (*p == ' ' || *p == '\t') {
            p++;
        }
        bytes = strtoull(p, &end, 10);
        if (end == p) {
            fprintf(stderr, "%s: malformed region record\n", path);
            fclose(fh);
            return GPGPU_ERR_FORMAT;
        }
        if (bytes > MAX_REGION_BYTES) {
            fprintf(stderr, "%s: region at 0x%llx is %llu bytes, refusing\n",
                    path, addr, bytes);
            fclose(fh);
            return GPGPU_ERR_RANGE;
        }
        {
            uint64_t phys = 0;
            uint64_t phys_end = 0;
            int rc = gpgpu_fpga_translate(dev, (uint64_t)addr, &phys);
            if (rc != GPGPU_OK) {
                fprintf(stderr,
                        "%s: the region at 0x%llx (%llu bytes) is inside neither"
                        " aperture: the device memory does not cover it\n",
                        path, addr, bytes);
                fclose(fh);
                return GPGPU_ERR_RANGE;
            }
            rc = gpgpu_fpga_translate(dev, (uint64_t)addr + bytes - 1u, &phys_end);
            if (rc != GPGPU_OK || phys_end - phys != bytes - 1u) {
                fprintf(stderr,
                        "%s: the region at 0x%llx (%llu bytes) crosses the end of"
                        " an aperture\n", path, addr, bytes);
                fclose(fh);
                return GPGPU_ERR_RANGE;
            }
        }
        if (!do_zero) {
            continue;
        }
        while (done < bytes) {
            uint64_t chunk = bytes - done;
            int rc;

            if (chunk > (uint64_t)RUN_WORDS * 4u) {
                chunk = (uint64_t)RUN_WORDS * 4u;
            }
            rc = timed_h2c(dev, (uint64_t)addr + done, zeros, (size_t)chunk);
            if (rc != GPGPU_OK) {
                fprintf(stderr, "%s: cannot zero the region at 0x%llx: %s\n",
                        path, addr, gpgpu_strerror(rc));
                fclose(fh);
                return rc;
            }
            done += chunk;
        }
    }
    fclose(fh);
    return GPGPU_OK;
}

/* ------------------------------------------------------------------ */
/* golden file                                                        */
/* ------------------------------------------------------------------ */

static int load_golden(const char *path, uint32_t **words_out, size_t *count_out)
{
    FILE *fh;
    char *text;
    long size;
    char *p;
    uint32_t *words = NULL;
    size_t count = 0;
    size_t cap = 0;

    fh = fopen(path, "rb");
    if (fh == NULL) {
        fprintf(stderr, "cannot open %s\n", path);
        return GPGPU_ERR_NOTFOUND;
    }
    if (fseek(fh, 0, SEEK_END) != 0) {
        fclose(fh);
        return GPGPU_ERR_IO;
    }
    size = ftell(fh);
    if (size < 0) {
        fclose(fh);
        return GPGPU_ERR_IO;
    }
    rewind(fh);
    text = (char *)malloc((size_t)size + 1u);
    if (text == NULL) {
        fclose(fh);
        return GPGPU_ERR_IO;
    }
    if (fread(text, 1u, (size_t)size, fh) != (size_t)size) {
        free(text);
        fclose(fh);
        return GPGPU_ERR_IO;
    }
    fclose(fh);
    text[size] = '\0';

    p = text;
    while (*p != '\0') {
        char *end = NULL;
        unsigned long long v;

        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n' || *p == ',') {
            p++;
        }
        if (*p == '\0') {
            break;
        }
        if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) {
            p += 2;
        }
        v = strtoull(p, &end, 16);
        if (end == p) {
            fprintf(stderr, "%s: malformed golden word\n", path);
            free(text);
            free(words);
            return GPGPU_ERR_FORMAT;
        }
        p = end;
        if (count == cap) {
            uint32_t *bigger;
            cap = (cap == 0u) ? 1024u : cap * 2u;
            bigger = (uint32_t *)realloc(words, cap * sizeof(uint32_t));
            if (bigger == NULL) {
                free(text);
                free(words);
                return GPGPU_ERR_IO;
            }
            words = bigger;
        }
        words[count++] = (uint32_t)v;
    }
    free(text);
    *words_out = words;
    *count_out = count;
    return GPGPU_OK;
}

/* ------------------------------------------------------------------ */
/* result window                                                      */
/* ------------------------------------------------------------------ */

static int write_words(const char *path, const uint32_t *words, size_t count)
{
    FILE *fh;
    size_t i;

    fh = fopen(path, "w");
    if (fh == NULL) {
        fprintf(stderr, "cannot write %s\n", path);
        return GPGPU_ERR_IO;
    }
    for (i = 0; i < count; i++) {
        fprintf(fh, "%08x\n", words[i]);
    }
    fclose(fh);
    return GPGPU_OK;
}

/* ------------------------------------------------------------------ */
/* main                                                               */
/* ------------------------------------------------------------------ */

int main(int argc, char **argv)
{
    options_t opt;
    arg_table_t args;
    gpgpu_fpga_cfg_t cfg;
    gpgpu_fpga_t *dev = NULL;
    char path[2048];
    uint64_t entry = 0, kargs = 0, dump_addr = 0, dump_bytes = 0;
    uint64_t exit_addr = 0, exit_bytes = 0;
    uint64_t grid[3] = { 1, 1, 1 }, block[3] = { 1, 1, 1 };
    uint64_t lmem = 0, entry_warps = 1;
    uint32_t *golden = NULL;
    size_t golden_count = 0;
    uint32_t *result = NULL;
    size_t result_words = 0;
    size_t matched = 0;
    int rc;
    int i;
    int have_dump = 0;
    int have_exit = 0;
    int wait_failed = 0;
    double g_kernel_ms = 0.0;
    uint64_t mcycle = 0;
    uint64_t minstret = 0;
    uint32_t kernel_cycles = 0;

    memset(&opt, 0, sizeof(opt));
    opt.backend = GPGPU_BACKEND_SIM;
    opt.mem_dev = "/dev/mem";
    opt.bar_res = GPGPU_DEFAULT_BAR_RES;
    opt.dma_dev = GPGPU_DEFAULT_DMA_DEV;
    opt.dma_base = GPGPU_DEFAULT_DMA_BASE;
    opt.dma_chunk = GPGPU_DEFAULT_DMA_CHUNK;
    opt.clock_mhz = 20.0;
    opt.ap0_base = 0;
    opt.ap1_base = 0x180000000ull;
    opt.ap2_base = 0xffd80000ull;
    opt.timeout_ms = 10000u;
    opt.write_dumps = 1;

    if (argc < 2) {
        usage(argv[0]);
        return 2;
    }
    snprintf(opt.dir, sizeof(opt.dir), "%s", argv[1]);
    opt.dump_dir = opt.dir;

    for (i = 2; i < argc; i++) {
        const char *a = argv[i];
        uint64_t v = 0;

#define NEED_VALUE() do { \
        if (i + 1 >= argc) { \
            fprintf(stderr, "%s needs a value\n", a); \
            return 2; \
        } \
    } while (0)

        if (strcmp(a, "--backend") == 0) {
            NEED_VALUE();
            i++;
            if (strcmp(argv[i], "sim") == 0) {
                opt.backend = GPGPU_BACKEND_SIM;
            } else if (strcmp(argv[i], "mmio") == 0) {
                opt.backend = GPGPU_BACKEND_MMIO;
            } else if (strcmp(argv[i], "qdma") == 0) {
                opt.backend = GPGPU_BACKEND_QDMA;
            } else {
                fprintf(stderr, "unknown backend %s\n", argv[i]);
                return 2;
            }
        } else if (strcmp(a, "--golden") == 0) {
            NEED_VALUE();
            i++;
            opt.golden = argv[i];
        } else if (strcmp(a, "--load-golden") == 0) {
            opt.load_golden = 1;
        } else if (strcmp(a, "--mem-dev") == 0) {
            NEED_VALUE();
            i++;
            opt.mem_dev = argv[i];
        } else if (strcmp(a, "--bar") == 0) {
            NEED_VALUE();
            i++;
            opt.bar = argv[i];
        } else if (strcmp(a, "--bar-offset") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --bar-offset %s\n", argv[i]);
                return 2;
            }
            opt.bar_offset = v;
        } else if (strcmp(a, "--bar-length") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --bar-length %s\n", argv[i]);
                return 2;
            }
            opt.bar_length = v;
        } else if (strcmp(a, "--bar-res") == 0) {
            NEED_VALUE();
            i++;
            opt.bar_res = argv[i];
        } else if (strcmp(a, "--dma-dev") == 0) {
            NEED_VALUE();
            i++;
            opt.dma_dev = argv[i];
        } else if (strcmp(a, "--dma-base") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --dma-base %s\n", argv[i]);
                return 2;
            }
            opt.dma_base = v;
        } else if (strcmp(a, "--dma-chunk") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --dma-chunk %s\n", argv[i]);
                return 2;
            }
            opt.dma_chunk = v;
        } else if (strcmp(a, "--clock-mhz") == 0) {
            NEED_VALUE();
            i++;
            opt.clock_mhz = strtod(argv[i], NULL);
            if (!(opt.clock_mhz > 0.0)) {
                fprintf(stderr, "bad --clock-mhz %s\n", argv[i]);
                return 2;
            }
        } else if (strcmp(a, "--ap0-base") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap0-base %s\n", argv[i]);
                return 2;
            }
            opt.ap0_base = v;
        } else if (strcmp(a, "--ap1-base") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap1-base %s\n", argv[i]);
                return 2;
            }
            opt.ap1_base = v;
        } else if (strcmp(a, "--ap2-base") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap2-base %s\n", argv[i]);
                return 2;
            }
            opt.ap2_base = v;
        } else if (strcmp(a, "--ap2-bytes") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap2-bytes %s\n", argv[i]);
                return 2;
            }
            opt.ap2_bytes = v;
        } else if (strcmp(a, "--ap0-bytes") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap0-bytes %s\n", argv[i]);
                return 2;
            }
            opt.ap0_bytes = v;
        } else if (strcmp(a, "--ap1-bytes") == 0) {
            NEED_VALUE();
            i++;
            if (parse_hex64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --ap1-bytes %s\n", argv[i]);
                return 2;
            }
            opt.ap1_bytes = v;
        } else if (strcmp(a, "--timeout-ms") == 0) {
            NEED_VALUE();
            i++;
            if (parse_u64(argv[i], &v) != 0) {
                fprintf(stderr, "bad --timeout-ms %s\n", argv[i]);
                return 2;
            }
            opt.timeout_ms = (uint32_t)v;
        } else if (strcmp(a, "--dump-dir") == 0) {
            NEED_VALUE();
            i++;
            opt.dump_dir = argv[i];
        } else if (strcmp(a, "--no-dumps") == 0) {
            opt.write_dumps = 0;
        } else if (strcmp(a, "--name") == 0) {
            NEED_VALUE();
            i++;
            opt.name = argv[i];
        } else if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            usage(argv[0]);
            return 0;
        } else {
            fprintf(stderr, "unknown option %s\n", a);
            usage(argv[0]);
            return 2;
        }
#undef NEED_VALUE
    }

    if (opt.name == NULL) {
        opt.name = base_name(opt.dir);
    }

    printf("=========================================================\n");
    printf(" gpgpu_board_test: %s\n", opt.name);
    printf("=========================================================\n");
    if (opt.backend == GPGPU_BACKEND_SIM) {
        printf("[notice] the sim backend is a register/memory model: it executes no\n");
        printf("[notice] kernel, so a run here is not a board level verification.\n");
    } else {
        printf("[notice] this run talks to the Alveo V80: the register block comes from\n");
        printf("[notice] the PCIe BAR and the device memory from the board HBM.\n");
    }

    /* ---- launch contract ------------------------------------------------ */
    snprintf(path, sizeof(path), "%s/launch.args", opt.dir);
    if (load_launch_args(path, &args) != 0) {
        fprintf(stderr, "cannot read the launch contract %s\n", path);
        return 1;
    }
    if (arg_get_u64(&args, "ENTRY", &entry) != 0 ||
        arg_get_u64(&args, "KARGS", &kargs) != 0 ||
        arg_get_u64(&args, "GRID_X", &grid[0]) != 0 ||
        arg_get_u64(&args, "GRID_Y", &grid[1]) != 0 ||
        arg_get_u64(&args, "GRID_Z", &grid[2]) != 0 ||
        arg_get_u64(&args, "BLOCK_X", &block[0]) != 0 ||
        arg_get_u64(&args, "BLOCK_Y", &block[1]) != 0 ||
        arg_get_u64(&args, "BLOCK_Z", &block[2]) != 0 ||
        arg_get_u64(&args, "LMEM", &lmem) != 0 ||
        arg_get_u64(&args, "ENTRY_WARPS", &entry_warps) != 0 ||
        arg_get_u64(&args, "DUMP_ADDR", &dump_addr) != 0 ||
        arg_get_u64(&args, "DUMP_BYTES", &dump_bytes) != 0) {
        fprintf(stderr, "%s: the launch contract is incomplete\n", path);
        return 1;
    }
    have_dump = 1;
    (void)arg_get_u64(&args, "DUMP2_ADDR", &exit_addr);
    (void)arg_get_u64(&args, "DUMP2_BYTES", &exit_bytes);
    have_exit = (exit_addr != 0u && exit_bytes != 0u);

    printf("[info] entry 0x%llx, kargs 0x%llx, grid %llu,%llu,%llu,"
           " block %llu,%llu,%llu, lmem %llu, entry warps %llu\n",
           (unsigned long long)entry, (unsigned long long)kargs,
           (unsigned long long)grid[0], (unsigned long long)grid[1],
           (unsigned long long)grid[2], (unsigned long long)block[0],
           (unsigned long long)block[1], (unsigned long long)block[2],
           (unsigned long long)lmem, (unsigned long long)entry_warps);
    printf("[info] result window 0x%llx .. 0x%llx (%llu bytes)\n",
           (unsigned long long)dump_addr,
           (unsigned long long)(dump_addr + dump_bytes),
           (unsigned long long)dump_bytes);

    /* ---- golden --------------------------------------------------------- */
    if (opt.golden != NULL) {
        rc = load_golden(opt.golden, &golden, &golden_count);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot read the golden %s: %s\n",
                    opt.golden, gpgpu_strerror(rc));
            return 1;
        }
        printf("[info] golden: %s (%zu words)\n", opt.golden, golden_count);
    }

    /* ---- open ----------------------------------------------------------- */
    gpgpu_fpga_cfg_defaults(&cfg);
    cfg.backend = opt.backend;
    cfg.mem_dev = opt.mem_dev;
    cfg.bar = opt.bar;
    cfg.bar_offset = opt.bar_offset;
    cfg.bar_length = opt.bar_length;
    cfg.bar_res = opt.bar_res;
    cfg.dma_dev = opt.dma_dev;
    cfg.dma_base = opt.dma_base;
    cfg.dma_chunk = opt.dma_chunk;
    cfg.ap0_base = opt.ap0_base;
    cfg.ap1_base = opt.ap1_base;
    cfg.ap2_base = opt.ap2_base;
    if (opt.ap0_bytes != 0u) {
        cfg.ap0_bytes = opt.ap0_bytes;
    }
    if (opt.ap1_bytes != 0u) {
        cfg.ap1_bytes = opt.ap1_bytes;
    }
    if (opt.ap2_bytes != 0u) {
        cfg.ap2_bytes = opt.ap2_bytes;
    }

    if (opt.backend == GPGPU_BACKEND_MMIO && opt.bar == NULL) {
        fprintf(stderr, "the mmio backend needs the PCI BDF of the register BAR"
                        " (--bar 0000:15:00.0)\n");
        return 2;
    }

    rc = gpgpu_fpga_open(&dev, &cfg);
    if (rc != GPGPU_OK) {
        fprintf(stderr, "cannot open the device: %s\n", gpgpu_strerror(rc));
        return 1;
    }
    printf("[info] backend %s\n", gpgpu_fpga_backend_name(dev));

    {
        gpgpu_aperture_t ap0, ap1, ap2;
        rc = gpgpu_fpga_set_aperture_bases(dev, opt.ap0_base, opt.ap1_base,
                                          opt.ap2_base);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot set the aperture bases: %s\n",
                    gpgpu_strerror(rc));
            gpgpu_fpga_close(dev);
            return 1;
        }
        rc = gpgpu_fpga_get_apertures(dev, &ap0, &ap1, &ap2);
        if (rc != GPGPU_OK) {
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] aperture 0: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
               (unsigned long long)ap0.base,
               (unsigned long long)(ap0.base + ap0.bytes),
               (unsigned long long)ap0.bytes);
        printf("[info] aperture 1: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
               (unsigned long long)ap1.base,
               (unsigned long long)(ap1.base + ap1.bytes),
               (unsigned long long)ap1.bytes);
        printf("[info] aperture 2: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
               (unsigned long long)ap2.base,
               (unsigned long long)(ap2.base + ap2.bytes),
               (unsigned long long)ap2.bytes);
        printf("[info] physical device memory: %llu bytes\n",
               (unsigned long long)gpgpu_fpga_phys_bytes(dev));
    }

    /* ---- load the images ------------------------------------------------ */
    snprintf(path, sizeof(path), "%s/image.hex", opt.dir);
    if (!file_exists(path)) {
        fprintf(stderr, "the artefact %s is missing: run"
                        " \"tools/host/gpgpu_host.py prepare\" first\n", path);
        gpgpu_fpga_close(dev);
        return 1;
    }
    {
        uint64_t words = 0;
        rc = load_flat_image(dev, path, &words);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot load %s: %s\n", path, gpgpu_strerror(rc));
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] loaded %llu words from the flat image (aperture 0)\n",
               (unsigned long long)words);
    }

    snprintf(path, sizeof(path), "%s/program.sparse", opt.dir);
    if (file_exists(path)) {
        uint64_t words = 0;
        rc = load_sparse_image(dev, path, &words);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot load %s: %s\n", path, gpgpu_strerror(rc));
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] loaded %llu words from the sparse image (aperture 1)\n",
               (unsigned long long)words);
    } else {
        printf("[warn] %s is missing: the aperture 1 holds no kernel image\n",
               path);
    }

    snprintf(path, sizeof(path), "%s/regions.map", opt.dir);
    if (file_exists(path)) {
        rc = load_regions(dev, path, 1);
        if (rc != GPGPU_OK) {
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] the mapped regions are present and zeroed\n");
    }

    printf("[info] the loaded images reach physical offset 0x%llx"
           " (%llu bytes of the device memory)\n",
           (unsigned long long)gpgpu_fpga_phys_high_water(dev),
           (unsigned long long)gpgpu_fpga_phys_high_water(dev));

    /* ---- optional: stand in for the kernel output ------------------------ */
    if (opt.load_golden) {
        uint64_t phys = 0;

        if (opt.backend != GPGPU_BACKEND_SIM) {
            fprintf(stderr, "--load-golden is only meaningful for the sim backend;"
                            " it would fake a result on real hardware\n");
            gpgpu_fpga_close(dev);
            return 1;
        }
        if (golden == NULL) {
            fprintf(stderr, "--load-golden needs --golden\n");
            gpgpu_fpga_close(dev);
            return 1;
        }
        rc = gpgpu_fpga_translate(dev, dump_addr, &phys);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "the result window 0x%llx is inside neither aperture\n",
                    (unsigned long long)dump_addr);
            gpgpu_fpga_close(dev);
            return 1;
        }
        rc = timed_h2c(dev, dump_addr, golden, golden_count * 4u);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot load the golden into the device memory: %s\n",
                    gpgpu_strerror(rc));
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] sim backend: the golden was loaded into the result window"
               " as a stand in for the kernel output.  The model executes no"
               " kernel.\n");
    }

    /* ---- clear the performance counters --------------------------------- */
    /* gpgpu_fpga_launch() does not clear them, so without this the counters of
     * every earlier launch on the card would be added to the numbers of this
     * run and the measured bandwidth would be a sum over several kernels. */
    gpgpu_fpga_reg_write(dev, GPGPU_REG_CTRL, GPGPU_CTRL_PMU_CLEAR);

    /* ---- launch --------------------------------------------------------- */
    {
        gpgpu_fpga_launch_t cmd;

        memset(&cmd, 0, sizeof(cmd));
        cmd.entry = entry;
        cmd.kargs = kargs;
        cmd.grid[0] = (uint32_t)grid[0];
        cmd.grid[1] = (uint32_t)grid[1];
        cmd.grid[2] = (uint32_t)grid[2];
        cmd.block[0] = (uint32_t)block[0];
        cmd.block[1] = (uint32_t)block[1];
        cmd.block[2] = (uint32_t)block[2];
        cmd.lmem = (uint32_t)lmem;
        cmd.entry_warps = (uint32_t)entry_warps;

        rc = gpgpu_fpga_launch(dev, &cmd);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "the launch failed: %s\n", gpgpu_strerror(rc));
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] launched\n");
    }

    {
        double t_wait0 = now_ms();
        int wait_rc = gpgpu_fpga_wait(dev, opt.timeout_ms);
        g_kernel_ms = now_ms() - t_wait0;
        rc = wait_rc;
        if (wait_rc != GPGPU_OK) {
            wait_failed = 1;
            fprintf(stderr, "the kernel did not complete: %s\n",
                    gpgpu_strerror(wait_rc));
        }
    }

    {
        gpgpu_fpga_result_t res;
        gpgpu_fpga_result(dev, &res);
        printf("[info] status 0x%04x, err_code %u, err_pc 0x%llx, cta_done %u,"
               " mem_err_cnt %u, mcycle %llu, minstret %llu\n",
               res.status, res.err_code, (unsigned long long)res.err_pc,
               res.cta_done, res.mem_err_cnt,
               (unsigned long long)res.mcycle, (unsigned long long)res.minstret);
        if ((res.status & GPGPU_ST_HALTED) != 0u) {
            fprintf(stderr, "the GPU halted: err_code %u, err_pc 0x%llx,"
                            " err_instr 0x%08x\n",
                    res.err_code, (unsigned long long)res.err_pc, res.err_instr);
        }
        if (res.mem_err_cnt != 0u) {
            fprintf(stderr, "the device counted %u memory accesses that matched"
                            " no aperture\n", res.mem_err_cnt);
        }
        mcycle = res.mcycle;
        minstret = res.minstret;
    }

    /* ---- measured numbers ------------------------------------------------ */
    {
        uint32_t caps1 = gpgpu_fpga_reg_read(dev, GPGPU_REG_CAPS1);
        uint32_t beat_bytes = caps1 & 0xFFu;
        uint32_t events = (caps1 >> 8) & 0xFFu;
        uint32_t sel;
        uint32_t pmu_val[PMU_EVENT_COUNT];
        double gpu_ms = 0.0;

        printf("[metrics] launch to completion %.3f ms (wall clock)\n", g_kernel_ms);
        printf("[metrics] mcycle %llu and minstret %llu are free running since the"
               " last reset and are not the kernel time\n",
               (unsigned long long)mcycle, (unsigned long long)minstret);
        memset(pmu_val, 0, sizeof(pmu_val));
        for (sel = 0; sel < events && sel < PMU_EVENT_COUNT; sel++) {
            uint32_t value = 0;
            if (gpgpu_fpga_pmu_read(dev, sel, &value) == GPGPU_OK) {
                pmu_val[sel] = value;
                if (opt.backend == GPGPU_BACKEND_SIM) {
                    printf("[metrics] pmu[%u] = %u\n", sel, value);
                } else {
                    printf("[metrics] pmu[%2u] %-10s = %u\n", sel,
                           pmu_names[sel], value);
                }
            }
        }

        /* The PMU counters are cleared before every launch (CTRL.pmu_clear),
         * so event 0 is the cycle count of this kernel.  mcycle is not: the
         * core only clears it on reset, which is why it grows from test to
         * test on the same card. */
        kernel_cycles = pmu_val[PMU_CYCLES];
        if (opt.backend != GPGPU_BACKEND_SIM) {
            if (opt.clock_mhz > 0.0) {
                gpu_ms = (double)kernel_cycles / (opt.clock_mhz * 1000.0);
                printf("[metrics] kernel cycles %u (pmu[0], cleared before the"
                       " launch), clock %.3f MHz -> %.3f ms of GPU time\n",
                       kernel_cycles, opt.clock_mhz, gpu_ms);
            } else {
                printf("[metrics] kernel cycles %u (pmu[0]); the GPU clock is"
                       " unknown, so no time is derived\n", kernel_cycles);
            }
        }

        /* Device side memory bandwidth: the two PMU counters count the read
         * and write beats the GPU issued to the device memory, and CAPS1[7:0]
         * is the number of bytes per beat. */
        if (opt.backend != GPGPU_BACKEND_SIM && beat_bytes != 0u) {
            uint64_t beats = (uint64_t)pmu_val[PMU_MEM_READ]
                           + (uint64_t)pmu_val[PMU_MEM_WRITE];
            uint64_t bytes = beats * (uint64_t)beat_bytes;

            printf("[metrics] device memory %llu bytes (mem_read %u + mem_write %u"
                   " beats x %u B)\n",
                   (unsigned long long)bytes, pmu_val[PMU_MEM_READ],
                   pmu_val[PMU_MEM_WRITE], beat_bytes);
            if (gpu_ms > 0.0) {
                printf("[metrics] device memory bandwidth %.2f MiB/s over %.3f ms"
                       " of GPU time\n",
                       ((double)bytes / (1024.0 * 1024.0)) / (gpu_ms / 1000.0),
                       gpu_ms);
            } else {
                printf("[metrics] device memory bandwidth not computed: the GPU"
                       " clock is unknown\n");
            }
        }
    }

    /* ---- read the result window back ------------------------------------ */
    if (have_dump && dump_bytes != 0u && (dump_bytes % 4u) == 0u) {
        result_words = (size_t)(dump_bytes / 4u);
        result = (uint32_t *)calloc(result_words, sizeof(uint32_t));
        if (result == NULL) {
            gpgpu_fpga_close(dev);
            return 1;
        }
        rc = timed_c2h(dev, result, dump_addr, (size_t)dump_bytes);
        if (rc != GPGPU_OK) {
            fprintf(stderr, "cannot read the result window: %s\n",
                    gpgpu_strerror(rc));
            free(result);
            gpgpu_fpga_close(dev);
            return 1;
        }
        printf("[info] read back %zu words from the result window\n",
               result_words);

        if (opt.write_dumps) {
            /* In the sim backend the window holds the injected golden, not a
             * hardware result, so it must not land in a file that the shared
             * checker would mistake for an RTL dump. */
            if (opt.backend == GPGPU_BACKEND_SIM) {
                snprintf(path, sizeof(path), "%s/out.sim.rtl", opt.dump_dir);
            } else {
                snprintf(path, sizeof(path), "%s/out.rtl", opt.dump_dir);
            }
            if (write_words(path, result, result_words) != GPGPU_OK) {
                free(result);
                gpgpu_fpga_close(dev);
                return 1;
            }
            printf("[info] wrote %s\n", path);
        }
    }

    if (have_exit && opt.backend != GPGPU_BACKEND_SIM) {
        uint32_t exit_word = 0;

        rc = timed_c2h(dev, &exit_word, exit_addr, 4u);
        if (rc == GPGPU_OK) {
            if (opt.write_dumps) {
                snprintf(path, sizeof(path), "%s/exit.rtl", opt.dump_dir);
                if (write_words(path, &exit_word, 1u) == GPGPU_OK) {
                    printf("[info] exit mailbox 0x%08x, wrote %s\n",
                           exit_word, path);
                }
            }
        } else {
            printf("[warn] the exit mailbox at 0x%llx is not readable: %s\n",
                   (unsigned long long)exit_addr, gpgpu_strerror(rc));
        }
    } else if (have_exit) {
        printf("[info] the exit mailbox is not read in the sim backend: the model"
               " executes no kernel, so there is no exit status to report\n");
    }

    /* ---- compare against the golden -------------------------------------- */
    if (golden != NULL && result != NULL) {
        size_t n = (golden_count < result_words) ? golden_count : result_words;

        for (i = 0; i < (int)n; i++) {
            if (golden[i] == result[i]) {
                matched++;
            }
        }
        if (golden_count != result_words) {
            printf("[info] the golden has %zu words, the result window %zu\n",
                   golden_count, result_words);
        }
        printf("[info] %zu of %zu words match the golden\n", matched, n);
        if (matched != n) {
            size_t shown = 0;
            for (i = 0; i < (int)n && shown < 8u; i++) {
                if (golden[i] != result[i]) {
                    printf("  word %5d got %08x expected %08x\n",
                           i, result[i], golden[i]);
                    shown++;
                }
            }
        }
    }

    /* ---- transfer totals ------------------------------------------------- */
    /* Every transfer of the run is done at this point, so the device to host
     * totals include the result window and the exit mailbox. */
    {
        double h2c_mbs = (g_h2c_ms > 0.0)
                       ? ((double)g_h2c_bytes / (1024.0 * 1024.0)) / (g_h2c_ms / 1000.0)
                       : 0.0;
        double c2h_mbs = (g_c2h_ms > 0.0)
                       ? ((double)g_c2h_bytes / (1024.0 * 1024.0)) / (g_c2h_ms / 1000.0)
                       : 0.0;

        printf("[metrics] host->device %llu bytes in %.3f ms (%.2f MiB/s)\n",
               (unsigned long long)g_h2c_bytes, g_h2c_ms, h2c_mbs);
        printf("[metrics] device->host %llu bytes in %.3f ms (%.2f MiB/s)\n",
               (unsigned long long)g_c2h_bytes, g_c2h_ms, c2h_mbs);
    }

    /* ---- result line ---------------------------------------------------- */
    {
        const char *verdict;
        int failed = 0;

        if (golden == NULL || result == NULL) {
            verdict = "INCOMPLETE";
            failed = 1;
        } else if (matched != golden_count || golden_count != result_words) {
            verdict = (opt.backend == GPGPU_BACKEND_SIM) ? "SIM-FAIL" : "FAIL";
            failed = 1;
        } else {
            verdict = (opt.backend == GPGPU_BACKEND_SIM) ? "SIM-PASS" : "PASS";
        }
        if (wait_failed) {
            failed = 1;
        }
        if (opt.backend == GPGPU_BACKEND_SIM) {
            printf("RESULT: %s bench=%s backend=sim words=%zu matched=%zu"
                   " note=model-only-no-kernel-executed-not-a-board-verification\n",
                   verdict, opt.name, result_words, matched);
        } else {
            printf("RESULT: %s bench=%s backend=%s words=%zu matched=%zu"
                   " h2c_bytes=%llu h2c_ms=%.3f c2h_bytes=%llu c2h_ms=%.3f"
                   " kernel_wall_ms=%.3f kernel_cycles=%u mcycle=%llu"
                   " minstret=%llu\n",
                   verdict, opt.name, gpgpu_fpga_backend_name(dev), result_words,
                   matched, (unsigned long long)g_h2c_bytes, g_h2c_ms,
                   (unsigned long long)g_c2h_bytes, g_c2h_ms, g_kernel_ms,
                   kernel_cycles,
                   (unsigned long long)mcycle, (unsigned long long)minstret);
        }
        free(golden);
        free(result);
        gpgpu_fpga_close(dev);
        return failed ? 1 : 0;
    }
}
