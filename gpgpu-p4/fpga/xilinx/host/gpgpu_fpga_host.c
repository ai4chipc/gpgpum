/* Copyright (c) 2026 Independent GPGPU Project
 *
 * gpgpu_fpga_host.c -- host side driver for the Xilinx Alveo V80 GPU card.
 *
 * The "sim" backend below is an in-process model of the register block and of
 * the device memory.  It is NOT an RTL simulation: it executes no kernel, it
 * only reproduces the register semantics and the three aperture address
 * translations so that the host code can be exercised without hardware.
 *
 * The board path is the "qdma" backend: PF1 BAR4 is mapped from its sysfs
 * resource file (no root) and device memory is moved over the QDMA character
 * device.  That is the only combination the AVED shell build supports, because
 * MEM_BACKEND_AXI ties the host window of the register map off.
 */

#include "gpgpu_fpga_host.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(GPGPU_FPGA_MMIO) || defined(GPGPU_FPGA_QDMA)
#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>
#endif

/* ------------------------------------------------------------------ */
/* Device handle                                                      */
/* ------------------------------------------------------------------ */

#define SIM_PAGE_SHIFT   16u                 /* 64 KiB pages, as in the TB */
#define SIM_PAGE_BYTES   (1u << SIM_PAGE_SHIFT)
#define SIM_MAX_PHYS     0x4000000000ull     /* 256 GiB sanity limit      */

struct sim_state;

struct gpgpu_fpga_dev {
    gpgpu_backend_t backend;

    /* hardware backends (mmio and qdma) */
    int      fd;
    volatile uint32_t *regs;       /* register block of the BAR mapping */
    void    *map_base;             /* mmap() result, for munmap() */
    size_t   map_bytes;
    size_t   reg_bytes;

    /* qdma backend */
    int      dma_fd;
    uint64_t dma_base;             /* AXI address of physical memory 0 */
    uint64_t dma_chunk;            /* bytes per read()/write() */

    /* aperture configuration, refreshed from the device registers */
    uint64_t ap0_base, ap0_bytes;
    uint64_t ap1_base, ap1_bytes;
    uint64_t ap2_base, ap2_bytes;

    /* device memory allocator (bump allocator over aperture 0) */
    uint64_t alloc_cursor;

    /* highest physical offset written so far */
    uint64_t phys_high_water;

    struct sim_state *sim;
};

/* ------------------------------------------------------------------ */
/* Register block model (sim backend)                                 */
/* ------------------------------------------------------------------ */

#define SIM_PMU_EVENTS 8u

struct sim_state {
    uint8_t **pages;               /* sparse page table over physical memory */
    uint64_t  npages;
    uint64_t  phys_bytes;

    uint64_t ap0_base, ap0_bytes;
    uint64_t ap1_base, ap1_bytes;
    uint64_t ap2_base, ap2_bytes;

    uint64_t win_base;             /* physical offset of the host window */

    uint32_t scratch;
    uint32_t ctrl;
    uint32_t dcr_addr;
    uint32_t dcr_data;
    uint32_t pmu_sel;

    uint64_t mcycle;
    uint64_t minstret;
    uint32_t cta_done;
    uint32_t err_code;
    uint64_t err_pc;
    uint32_t err_instr;
    uint32_t mem_err_cnt;

    uint64_t pmu[SIM_PMU_EVENTS];

    uint32_t caps0;
    uint32_t caps1;

    /* DCR shadow: the model remembers what the host programmed */
    uint64_t dcr_startup_addr;
    uint64_t dcr_kernel_entry;
    uint64_t dcr_startup_arg;
    uint32_t dcr_block[3];
    uint32_t dcr_grid[3];
    uint32_t dcr_lmem;
    uint32_t dcr_block_size;
    uint32_t dcr_entry_warps;

    /* run state */
    int      busy;
    int      halted;
    uint64_t busy_left;
    uint64_t cycles_per_run;
    uint64_t step_per_poll;
};

const char *gpgpu_strerror(int code)
{
    switch (code) {
    case GPGPU_OK:            return "ok";
    case GPGPU_ERR_ARG:       return "invalid argument";
    case GPGPU_ERR_IO:        return "host io error";
    case GPGPU_ERR_TIMEOUT:   return "timeout";
    case GPGPU_ERR_RANGE:     return "address outside both apertures";
    case GPGPU_ERR_HALTED:    return "gpu halted with an error";
    case GPGPU_ERR_MEM:       return "device reported a memory error";
    case GPGPU_ERR_NOTSUP:    return "backend not supported by this build";
    case GPGPU_ERR_MAGIC:     return "bad magic or version";
    case GPGPU_ERR_NOTFOUND:  return "file not found";
    case GPGPU_ERR_FORMAT:    return "malformed file";
    default:                  return "unknown error";
    }
}

/* ------------------------------------------------------------------ */
/* Model helpers                                                      */
/* ------------------------------------------------------------------ */

static uint8_t *sim_page(struct sim_state *s, uint64_t phys, int create)
{
    uint64_t idx = phys >> SIM_PAGE_SHIFT;

    if (idx >= s->npages) {
        return NULL;
    }
    if (s->pages[idx] == NULL) {
        if (!create) {
            return NULL;
        }
        s->pages[idx] = (uint8_t *)calloc(1, SIM_PAGE_BYTES);
        if (s->pages[idx] == NULL) {
            return NULL;
        }
    }
    return s->pages[idx] + (phys & (SIM_PAGE_BYTES - 1u));
}

static void sim_reset_run(struct sim_state *s)
{
    s->busy = 0;
    s->halted = 0;
    s->busy_left = 0;
    s->err_code = 0;
    s->err_pc = 0;
    s->err_instr = 0;
    s->cta_done = 0;
    s->mem_err_cnt = 0;
    s->mcycle = 0;
    s->minstret = 0;
    memset(s->pmu, 0, sizeof(s->pmu));
}

static void sim_start_run(struct sim_state *s)
{
    s->busy = 1;
    s->halted = 0;
    s->busy_left = s->cycles_per_run;
    s->err_code = 0;
    s->err_pc = 0;
    s->err_instr = 0;
    s->cta_done = 0;
}

static void sim_tick(struct sim_state *s, uint64_t cycles)
{
    s->mcycle += cycles;
    s->minstret += cycles * 4u;
    s->pmu[0] += cycles;
    s->pmu[1] += cycles * 4u;
    if (s->busy) {
        if (s->busy_left > cycles) {
            s->busy_left -= cycles;
        } else {
            s->busy_left = 0;
            s->busy = 0;
            s->cta_done = (uint32_t)((uint64_t)s->dcr_grid[0] *
                                     (uint64_t)s->dcr_grid[1] *
                                     (uint64_t)s->dcr_grid[2]);
        }
    }
}

static void sim_dcr_write(struct sim_state *s, uint16_t addr, uint32_t value)
{
    switch (addr) {
    case GPGPU_DCR_STARTUP_ADDR_LO:
        s->dcr_startup_addr = (s->dcr_startup_addr & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_DCR_STARTUP_ADDR_HI:
        s->dcr_startup_addr = (s->dcr_startup_addr & 0x00000000FFFFFFFFull) |
                               ((uint64_t)value << 32);
        break;
    case GPGPU_DCR_KERNEL_ENTRY_LO:
        s->dcr_kernel_entry = (s->dcr_kernel_entry & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_DCR_KERNEL_ENTRY_HI:
        s->dcr_kernel_entry = (s->dcr_kernel_entry & 0x00000000FFFFFFFFull) |
                               ((uint64_t)value << 32);
        break;
    case GPGPU_DCR_STARTUP_ARG_LO:
        s->dcr_startup_arg = (s->dcr_startup_arg & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_DCR_STARTUP_ARG_HI:
        s->dcr_startup_arg = (s->dcr_startup_arg & 0x00000000FFFFFFFFull) |
                              ((uint64_t)value << 32);
        break;
    case GPGPU_DCR_BLOCK_DIM_X:
    case GPGPU_DCR_BLOCK_DIM_Y:
    case GPGPU_DCR_BLOCK_DIM_Z:
        s->dcr_block[addr - GPGPU_DCR_BLOCK_DIM_X] = value;
        break;
    case GPGPU_DCR_GRID_DIM_X:
    case GPGPU_DCR_GRID_DIM_Y:
    case GPGPU_DCR_GRID_DIM_Z:
        s->dcr_grid[addr - GPGPU_DCR_GRID_DIM_X] = value;
        break;
    case GPGPU_DCR_LMEM_SIZE:
        s->dcr_lmem = value;
        break;
    case GPGPU_DCR_BLOCK_SIZE:
        s->dcr_block_size = value;
        break;
    case GPGPU_DCR_ENTRY_WARPS:
        s->dcr_entry_warps = value;
        break;
    default:
        break;
    }
}

static uint32_t sim_status(const struct sim_state *s)
{
    uint32_t st = 0;

    if (s->busy) {
        st |= GPGPU_ST_BUSY;
    }
    if (s->halted) {
        st |= GPGPU_ST_HALTED;
    }
    if (!s->busy) {
        st |= GPGPU_ST_DCR_READY | GPGPU_ST_LAUNCH_READY;
    }
    if (s->mem_err_cnt != 0) {
        st |= GPGPU_ST_MEM_ERR;
    }
    return st;
}

static uint32_t sim_reg_read(struct sim_state *s, uint32_t off)
{
    switch (off) {
    case GPGPU_REG_MAGIC:    return GPGPU_MAGIC_VALUE;
    case GPGPU_REG_VERSION:  return GPGPU_VERSION_VALUE;
    case GPGPU_REG_CAPS0:    return s->caps0;
    case GPGPU_REG_CAPS1:    return s->caps1;
    case GPGPU_REG_SCRATCH:  return s->scratch;
    case GPGPU_REG_CTRL:     return s->ctrl;
    case GPGPU_REG_STATUS:   return sim_status(s);
    case GPGPU_REG_DCR_ADDR: return s->dcr_addr & 0xFFFu;
    case GPGPU_REG_DCR_DATA: return s->dcr_data;
    case GPGPU_REG_PMU_SEL:  return s->pmu_sel & 0xFu;
    case GPGPU_REG_PMU_DATA: {
        uint32_t sel = s->pmu_sel & 0xFu;
        return (sel < SIM_PMU_EVENTS) ? (uint32_t)s->pmu[sel] : 0u;
    }
    case GPGPU_REG_CTA_DONE:    return s->cta_done;
    case GPGPU_REG_ERR_CODE:    return s->err_code;
    case GPGPU_REG_ERR_PC_LO:   return (uint32_t)(s->err_pc & 0xFFFFFFFFull);
    case GPGPU_REG_ERR_PC_HI:   return (uint32_t)(s->err_pc >> 32);
    case GPGPU_REG_ERR_INSTR:   return s->err_instr;
    case GPGPU_REG_MCYCLE_LO:   return (uint32_t)(s->mcycle & 0xFFFFFFFFull);
    case GPGPU_REG_MCYCLE_HI:   return (uint32_t)(s->mcycle >> 32);
    case GPGPU_REG_MINSTRET_LO: return (uint32_t)(s->minstret & 0xFFFFFFFFull);
    case GPGPU_REG_MINSTRET_HI: return (uint32_t)(s->minstret >> 32);
    case GPGPU_REG_AP0_BASE_LO: return (uint32_t)(s->ap0_base & 0xFFFFFFFFull);
    case GPGPU_REG_AP0_BASE_HI: return (uint32_t)(s->ap0_base >> 32);
    case GPGPU_REG_AP0_BYTES_LO:return (uint32_t)(s->ap0_bytes & 0xFFFFFFFFull);
    case GPGPU_REG_AP0_BYTES_HI:return (uint32_t)(s->ap0_bytes >> 32);
    case GPGPU_REG_AP1_BASE_LO: return (uint32_t)(s->ap1_base & 0xFFFFFFFFull);
    case GPGPU_REG_AP1_BASE_HI: return (uint32_t)(s->ap1_base >> 32);
    case GPGPU_REG_AP1_BYTES_LO:return (uint32_t)(s->ap1_bytes & 0xFFFFFFFFull);
    case GPGPU_REG_AP1_BYTES_HI:return (uint32_t)(s->ap1_bytes >> 32);
    case GPGPU_REG_AP2_BASE_LO: return (uint32_t)(s->ap2_base & 0xFFFFFFFFull);
    case GPGPU_REG_AP2_BASE_HI: return (uint32_t)(s->ap2_base >> 32);
    case GPGPU_REG_AP2_BYTES_LO:return (uint32_t)(s->ap2_bytes & 0xFFFFFFFFull);
    case GPGPU_REG_AP2_BYTES_HI:return (uint32_t)(s->ap2_bytes >> 32);
    case GPGPU_REG_WIN_BASE_LO:return (uint32_t)(s->win_base & 0xFFFFFFFFull);
    case GPGPU_REG_WIN_BASE_HI:return (uint32_t)(s->win_base >> 32);
    case GPGPU_REG_MEM_ERR_CNT:return s->mem_err_cnt;
    default: break;
    }
    if (off >= GPGPU_WINDOW_OFFSET && off <= 0xFFFFu) {
        uint64_t phys = s->win_base + (off - GPGPU_WINDOW_OFFSET);
        uint8_t *p;

        if ((phys & 3u) != 0u || phys + 4u > s->phys_bytes) {
            s->mem_err_cnt++;
            return 0;
        }
        p = sim_page(s, phys, 0);
        if (p == NULL) {
            s->mem_err_cnt++;
            return 0;
        }
        return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
               ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
    }
    return 0;
}

static void sim_reg_write(struct sim_state *s, uint32_t off, uint32_t value)
{
    if (off >= GPGPU_WINDOW_OFFSET && off <= 0xFFFFu) {
        uint64_t phys = s->win_base + (off - GPGPU_WINDOW_OFFSET);
        uint8_t *p;

        if ((phys & 3u) != 0u || phys + 4u > s->phys_bytes) {
            s->mem_err_cnt++;
            return;
        }
        p = sim_page(s, phys, 1);
        if (p == NULL) {
            s->mem_err_cnt++;
            return;
        }
        p[0] = (uint8_t)(value & 0xFFu);
        p[1] = (uint8_t)((value >> 8) & 0xFFu);
        p[2] = (uint8_t)((value >> 16) & 0xFFu);
        p[3] = (uint8_t)((value >> 24) & 0xFFu);
        return;
    }

    switch (off) {
    case GPGPU_REG_SCRATCH:
        s->scratch = value;
        break;
    case GPGPU_REG_CTRL:
        s->ctrl = value;
        if ((value & GPGPU_CTRL_SRESET) != 0u) {
            sim_reset_run(s);
        }
        if ((value & GPGPU_CTRL_PMU_CLEAR) != 0u) {
            memset(s->pmu, 0, sizeof(s->pmu));
        }
        if ((value & GPGPU_CTRL_LAUNCH) != 0u) {
            sim_start_run(s);
        }
        break;
    case GPGPU_REG_DCR_ADDR:
        s->dcr_addr = value & 0xFFFu;
        break;
    case GPGPU_REG_DCR_DATA:
        s->dcr_data = value;
        sim_dcr_write(s, (uint16_t)(s->dcr_addr & 0xFFFu), value);
        break;
    case GPGPU_REG_PMU_SEL:
        s->pmu_sel = value & 0xFu;
        break;
    case GPGPU_REG_AP0_BASE_LO:
        s->ap0_base = (s->ap0_base & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_REG_AP0_BASE_HI:
        s->ap0_base = (s->ap0_base & 0x00000000FFFFFFFFull) | ((uint64_t)value << 32);
        break;
    case GPGPU_REG_AP1_BASE_LO:
        s->ap1_base = (s->ap1_base & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_REG_AP1_BASE_HI:
        s->ap1_base = (s->ap1_base & 0x00000000FFFFFFFFull) | ((uint64_t)value << 32);
        break;
    case GPGPU_REG_AP2_BASE_LO:
        s->ap2_base = (s->ap2_base & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_REG_AP2_BASE_HI:
        s->ap2_base = (s->ap2_base & 0x00000000FFFFFFFFull) | ((uint64_t)value << 32);
        break;
    case GPGPU_REG_WIN_BASE_LO:
        s->win_base = (s->win_base & 0xFFFFFFFF00000000ull) | value;
        break;
    case GPGPU_REG_WIN_BASE_HI:
        s->win_base = (s->win_base & 0x00000000FFFFFFFFull) | ((uint64_t)value << 32);
        break;
    case GPGPU_REG_LAUNCH:
        if (value != 0u) {
            sim_start_run(s);
        }
        break;
    default:
        break;
    }
}

/* ------------------------------------------------------------------ */
/* Configuration and open / close                                     */
/* ------------------------------------------------------------------ */

void gpgpu_fpga_cfg_defaults(gpgpu_fpga_cfg_t *cfg)
{
    if (cfg == NULL) {
        return;
    }
    memset(cfg, 0, sizeof(*cfg));
    cfg->backend = GPGPU_BACKEND_SIM;
    cfg->mem_dev = "/dev/mem";
    cfg->bar = NULL;
    cfg->bar_offset = 0;
    cfg->bar_length = 0;

    cfg->bar_res = GPGPU_DEFAULT_BAR_RES;
    cfg->dma_dev = GPGPU_DEFAULT_DMA_DEV;
    cfg->dma_base = GPGPU_DEFAULT_DMA_BASE;
    cfg->dma_chunk = GPGPU_DEFAULT_DMA_CHUNK;

    /* The model mirrors the testbench: a flat window at address 0 and a
     * sparse region at the link address 0x180000000.  Aperture 0 is sized so
     * that it also covers the Vortex per thread stacks, which the runtime
     * places at 0xffd80000. */
    cfg->ap0_base = 0;
    cfg->ap0_bytes = 0x00800000ull;          /* 8 MiB  */
    cfg->ap1_base = 0x180000000ull;
    cfg->ap1_bytes = 0x00100000ull;          /* 1 MiB  */
    cfg->ap2_base = 0xffd80000ull;
    cfg->ap2_bytes = 0x00200000ull;          /* 2 MiB  */

    cfg->sim_cycles = 1000u;
    cfg->sim_cycle_step = 64u;
    cfg->num_cores = 1u;
    cfg->num_warps = 4u;
    cfg->threads_per_warp = 32u;
    cfg->num_lanes = 4u;
    cfg->mem_beat_bytes = 32u;
    cfg->pmu_events = SIM_PMU_EVENTS;
}

#ifdef GPGPU_FPGA_MMIO
static int mmio_find_bar(const gpgpu_fpga_cfg_t *cfg, uint64_t *start_out,
                         uint64_t *size_out)
{
    char path[512];
    FILE *fh;
    int idx;

    snprintf(path, sizeof(path), "/sys/bus/pci/devices/%s/resource", cfg->bar);
    fh = fopen(path, "r");
    if (fh == NULL) {
        return GPGPU_ERR_NOTFOUND;
    }
    for (idx = 0; idx < 6; idx++) {
        unsigned long long start = 0, end = 0, flags = 0;

        if (fscanf(fh, "%llx %llx %llx", &start, &end, &flags) != 3) {
            break;
        }
        if (flags == 0ull || end <= start) {
            continue;                       /* not implemented */
        }
        if ((flags & 0x2ull) == 0ull) {
            continue;                       /* not a memory BAR */
        }
        *start_out = (uint64_t)start;
        *size_out = (uint64_t)(end - start + 1ull);
        fclose(fh);
        return GPGPU_OK;
    }
    fclose(fh);
    return GPGPU_ERR_NOTFOUND;
}
#endif /* GPGPU_FPGA_MMIO */

int gpgpu_fpga_open(gpgpu_fpga_t **out, const gpgpu_fpga_cfg_t *cfg)
{
    gpgpu_fpga_t *dev;

    if (out == NULL || cfg == NULL) {
        return GPGPU_ERR_ARG;
    }
    *out = NULL;

    dev = (gpgpu_fpga_t *)calloc(1, sizeof(*dev));
    if (dev == NULL) {
        return GPGPU_ERR_IO;
    }
    dev->backend = cfg->backend;
    dev->fd = -1;
    dev->dma_fd = -1;

    if (cfg->backend == GPGPU_BACKEND_MMIO) {
#ifdef GPGPU_FPGA_MMIO
        uint64_t bar_start = 0, bar_size = 0;
        uint64_t length = cfg->bar_length ? cfg->bar_length : 0x10000ull;
        uint64_t map_len;
        void *map;

        if (cfg->bar == NULL) {
            free(dev);
            return GPGPU_ERR_ARG;
        }
        if (mmio_find_bar(cfg, &bar_start, &bar_size) != GPGPU_OK) {
            free(dev);
            return GPGPU_ERR_NOTFOUND;
        }
        if (cfg->bar_offset + length > bar_size) {
            free(dev);
            return GPGPU_ERR_RANGE;
        }
        map_len = (cfg->bar_offset + length + 0xFFFull) & ~0xFFFull;
        dev->fd = open(cfg->mem_dev ? cfg->mem_dev : "/dev/mem", O_RDWR);
        if (dev->fd < 0) {
            fprintf(stderr,
                    "gpgpu_fpga_open: cannot open %s: %s\n"
                    "  mapping the PCIe BAR needs root (or a CAP_SYS_RAWIO capability)\n",
                    cfg->mem_dev ? cfg->mem_dev : "/dev/mem", strerror(errno));
            free(dev);
            return GPGPU_ERR_IO;
        }
        map = mmap(NULL, (size_t)map_len, PROT_READ | PROT_WRITE, MAP_SHARED,
                   dev->fd, (off_t)bar_start);
        if (map == MAP_FAILED) {
            fprintf(stderr,
                    "gpgpu_fpga_open: mmap of %s at 0x%llx failed: %s\n"
                    "  mapping the PCIe BAR needs root (or a CAP_SYS_RAWIO capability)\n",
                    cfg->mem_dev ? cfg->mem_dev : "/dev/mem",
                    (unsigned long long)bar_start, strerror(errno));
            close(dev->fd);
            free(dev);
            return GPGPU_ERR_IO;
        }
        dev->map_base = map;
        dev->map_bytes = (size_t)map_len;
        dev->regs = (uint32_t *)((unsigned char *)map + cfg->bar_offset);
        dev->reg_bytes = (size_t)length;
#else
        fprintf(stderr, "gpgpu_fpga_open: this build has no mmio backend;"
                        " rebuild with -DGPGPU_FPGA_MMIO\n");
        free(dev);
        return GPGPU_ERR_NOTSUP;
#endif
    } else if (cfg->backend == GPGPU_BACKEND_QDMA) {
#ifdef GPGPU_FPGA_QDMA
        uint64_t length = cfg->bar_length ? cfg->bar_length : 0x10000ull;
        uint64_t map_len = (cfg->bar_offset + length + 0xFFFull) & ~0xFFFull;
        const char *res_path = cfg->bar_res ? cfg->bar_res : GPGPU_DEFAULT_BAR_RES;
        const char *dma_path = cfg->dma_dev ? cfg->dma_dev : GPGPU_DEFAULT_DMA_DEV;
        void *map;

        /* mmap() can only map whole pages, so a register block that does not
         * start on a page boundary has to be reached through a different BAR
         * file rather than through an offset. */
        if ((cfg->bar_offset & 0xFFFull) != 0ull) {
            fprintf(stderr, "gpgpu_fpga_open: the BAR offset 0x%llx is not page"
                            " aligned, mmap() cannot map it\n",
                    (unsigned long long)cfg->bar_offset);
            free(dev);
            return GPGPU_ERR_ARG;
        }
        dev->fd = open(res_path, O_RDWR | O_SYNC);
        if (dev->fd < 0) {
            fprintf(stderr, "gpgpu_fpga_open: cannot open %s: %s\n",
                    res_path, strerror(errno));
            free(dev);
            return GPGPU_ERR_IO;
        }
        map = mmap(NULL, (size_t)map_len, PROT_READ | PROT_WRITE, MAP_SHARED,
                   dev->fd, (off_t)cfg->bar_offset);
        if (map == MAP_FAILED) {
            fprintf(stderr, "gpgpu_fpga_open: mmap of %s at 0x%llx failed: %s\n",
                    res_path, (unsigned long long)cfg->bar_offset,
                    strerror(errno));
            close(dev->fd);
            free(dev);
            return GPGPU_ERR_IO;
        }
        dev->map_base = map;
        dev->map_bytes = (size_t)map_len;
        dev->regs = (volatile uint32_t *)map;
        dev->reg_bytes = (size_t)length;

        dev->dma_fd = open(dma_path, O_RDWR);
        if (dev->dma_fd < 0) {
            fprintf(stderr, "gpgpu_fpga_open: cannot open %s: %s\n",
                    dma_path, strerror(errno));
            munmap(dev->map_base, dev->map_bytes);
            close(dev->fd);
            free(dev);
            return GPGPU_ERR_IO;
        }
        dev->dma_base = cfg->dma_base;
        dev->dma_chunk = cfg->dma_chunk ? cfg->dma_chunk : GPGPU_DEFAULT_DMA_CHUNK;
#else
        fprintf(stderr, "gpgpu_fpga_open: this build has no qdma backend;"
                        " rebuild with -DGPGPU_FPGA_QDMA\n");
        free(dev);
        return GPGPU_ERR_NOTSUP;
#endif
    } else {
        struct sim_state *s = (struct sim_state *)calloc(1, sizeof(*s));

        if (s == NULL) {
            free(dev);
            return GPGPU_ERR_IO;
        }
        s->ap0_base = cfg->ap0_base;
        s->ap0_bytes = cfg->ap0_bytes;
        s->ap1_base = cfg->ap1_base;
        s->ap1_bytes = cfg->ap1_bytes;
        s->ap2_base = cfg->ap2_base;
        s->ap2_bytes = cfg->ap2_bytes;
        s->phys_bytes = s->ap0_bytes + s->ap1_bytes + s->ap2_bytes;
        s->caps0 = (cfg->num_cores & 0xFFu) | ((cfg->num_warps & 0xFFu) << 8) |
                   ((cfg->threads_per_warp & 0xFFu) << 16) | ((cfg->num_lanes & 0xFFu) << 24);
        s->caps1 = (cfg->mem_beat_bytes & 0xFFu) | ((cfg->pmu_events & 0xFFu) << 8);
        s->cycles_per_run = cfg->sim_cycles ? cfg->sim_cycles : 1000u;
        s->step_per_poll = cfg->sim_cycle_step ? cfg->sim_cycle_step : 64u;
        s->npages = (s->phys_bytes + SIM_PAGE_BYTES - 1u) >> SIM_PAGE_SHIFT;
        if (s->phys_bytes == 0 || s->phys_bytes > SIM_MAX_PHYS ||
            s->npages > (1u << 24)) {
            fprintf(stderr, "gpgpu_fpga_open: the model cannot hold %llu bytes"
                            " of device memory\n",
                    (unsigned long long)s->phys_bytes);
            free(s);
            free(dev);
            return GPGPU_ERR_ARG;
        }
        s->pages = (uint8_t **)calloc((size_t)s->npages, sizeof(uint8_t *));
        if (s->pages == NULL) {
            free(s);
            free(dev);
            return GPGPU_ERR_IO;
        }
        dev->sim = s;
    }

    /* Verify that we are talking to the expected register block. */
    if (gpgpu_fpga_reg_read(dev, GPGPU_REG_MAGIC) != GPGPU_MAGIC_VALUE) {
        fprintf(stderr, "gpgpu_fpga_open: bad MAGIC 0x%08x (expected 0x%08x)\n",
                gpgpu_fpga_reg_read(dev, GPGPU_REG_MAGIC), GPGPU_MAGIC_VALUE);
        gpgpu_fpga_close(dev);
        return GPGPU_ERR_MAGIC;
    }
    if (gpgpu_fpga_reg_read(dev, GPGPU_REG_VERSION) != GPGPU_VERSION_VALUE) {
        fprintf(stderr, "gpgpu_fpga_open: bad VERSION 0x%08x (expected 0x%08x)\n",
                gpgpu_fpga_reg_read(dev, GPGPU_REG_VERSION), GPGPU_VERSION_VALUE);
        gpgpu_fpga_close(dev);
        return GPGPU_ERR_MAGIC;
    }
    {
        gpgpu_aperture_t ap0, ap1, ap2;
        if (gpgpu_fpga_get_apertures(dev, &ap0, &ap1, &ap2) != GPGPU_OK) {
            gpgpu_fpga_close(dev);
            return GPGPU_ERR_IO;
        }
    }
    *out = dev;
    return GPGPU_OK;
}

void gpgpu_fpga_close(gpgpu_fpga_t *dev)
{
    if (dev == NULL) {
        return;
    }
#if defined(GPGPU_FPGA_MMIO) || defined(GPGPU_FPGA_QDMA)
    if (dev->map_base != NULL) {
        munmap(dev->map_base, dev->map_bytes);
        dev->map_base = NULL;
        dev->regs = NULL;
    }
    if (dev->fd >= 0) {
        close(dev->fd);
        dev->fd = -1;
    }
    if (dev->dma_fd >= 0) {
        close(dev->dma_fd);
        dev->dma_fd = -1;
    }
#endif
    if (dev->sim != NULL) {
        uint64_t i;
        for (i = 0; i < dev->sim->npages; i++) {
            free(dev->sim->pages[i]);
        }
        free(dev->sim->pages);
        free(dev->sim);
        dev->sim = NULL;
    }
    free(dev);
}

gpgpu_backend_t gpgpu_fpga_backend(const gpgpu_fpga_t *dev)
{
    return (dev == NULL) ? GPGPU_BACKEND_SIM : dev->backend;
}

const char *gpgpu_fpga_backend_name(const gpgpu_fpga_t *dev)
{
    if (dev == NULL) {
        return "none";
    }
    switch (dev->backend) {
    case GPGPU_BACKEND_MMIO: return "mmio";
    case GPGPU_BACKEND_QDMA: return "qdma";
    default:                 return "sim";
    }
}

/* ------------------------------------------------------------------ */
/* Register access                                                    */
/* ------------------------------------------------------------------ */

uint32_t gpgpu_fpga_reg_read(gpgpu_fpga_t *dev, uint32_t offset)
{
    if (dev == NULL) {
        return 0;
    }
    if (dev->backend != GPGPU_BACKEND_SIM) {
        if (dev->regs == NULL || offset + 4u > dev->reg_bytes) {
            return 0;
        }
        return dev->regs[offset / 4u];
    }
    return sim_reg_read(dev->sim, offset);
}

void gpgpu_fpga_reg_write(gpgpu_fpga_t *dev, uint32_t offset, uint32_t value)
{
    if (dev == NULL) {
        return;
    }
    if (dev->backend != GPGPU_BACKEND_SIM) {
        if (dev->regs == NULL || offset + 4u > dev->reg_bytes) {
            return;
        }
        dev->regs[offset / 4u] = value;
        return;
    }
    sim_reg_write(dev->sim, offset, value);
}

uint64_t gpgpu_fpga_reg_read64(gpgpu_fpga_t *dev, uint32_t offset_lo, uint32_t offset_hi)
{
    uint32_t lo = gpgpu_fpga_reg_read(dev, offset_lo);
    uint32_t hi = gpgpu_fpga_reg_read(dev, offset_hi);

    return (uint64_t)lo | ((uint64_t)hi << 32);
}

int gpgpu_fpga_dcr_write(gpgpu_fpga_t *dev, uint16_t dcr_addr, uint32_t value)
{
    uint32_t spin;

    if (dev == NULL || dcr_addr > 0xFFFu) {
        return GPGPU_ERR_ARG;
    }
    gpgpu_fpga_reg_write(dev, GPGPU_REG_DCR_ADDR, dcr_addr);
    for (spin = 0; spin < 100000u; spin++) {
        if ((gpgpu_fpga_reg_read(dev, GPGPU_REG_STATUS) & GPGPU_ST_DCR_READY) != 0u) {
            break;
        }
    }
    if ((gpgpu_fpga_reg_read(dev, GPGPU_REG_STATUS) & GPGPU_ST_DCR_READY) == 0u) {
        return GPGPU_ERR_TIMEOUT;
    }
    gpgpu_fpga_reg_write(dev, GPGPU_REG_DCR_DATA, value);
    for (spin = 0; spin < 100000u; spin++) {
        if ((gpgpu_fpga_reg_read(dev, GPGPU_REG_STATUS) & GPGPU_ST_DCR_READY) != 0u) {
            return GPGPU_OK;
        }
    }
    return GPGPU_ERR_TIMEOUT;
}

/* ------------------------------------------------------------------ */
/* Apertures                                                          */
/* ------------------------------------------------------------------ */

int gpgpu_fpga_get_apertures(gpgpu_fpga_t *dev, gpgpu_aperture_t *ap0,
                             gpgpu_aperture_t *ap1, gpgpu_aperture_t *ap2)
{
    uint64_t ap0_base, ap0_bytes, ap1_base, ap1_bytes, ap2_base, ap2_bytes;

    if (dev == NULL) {
        return GPGPU_ERR_ARG;
    }
    ap0_base = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP0_BASE_LO, GPGPU_REG_AP0_BASE_HI);
    ap0_bytes = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP0_BYTES_LO, GPGPU_REG_AP0_BYTES_HI);
    ap1_base = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP1_BASE_LO, GPGPU_REG_AP1_BASE_HI);
    ap1_bytes = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP1_BYTES_LO, GPGPU_REG_AP1_BYTES_HI);
    ap2_base = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP2_BASE_LO, GPGPU_REG_AP2_BASE_HI);
    ap2_bytes = gpgpu_fpga_reg_read64(dev, GPGPU_REG_AP2_BYTES_LO, GPGPU_REG_AP2_BYTES_HI);

    dev->ap0_base = ap0_base;
    dev->ap0_bytes = ap0_bytes;
    dev->ap1_base = ap1_base;
    dev->ap1_bytes = ap1_bytes;
    dev->ap2_base = ap2_base;
    dev->ap2_bytes = ap2_bytes;

    if (ap0 != NULL) {
        ap0->base = ap0_base;
        ap0->bytes = ap0_bytes;
    }
    if (ap1 != NULL) {
        ap1->base = ap1_base;
        ap1->bytes = ap1_bytes;
    }
    if (ap2 != NULL) {
        ap2->base = ap2_base;
        ap2->bytes = ap2_bytes;
    }
    return GPGPU_OK;
}

int gpgpu_fpga_set_aperture_bases(gpgpu_fpga_t *dev, uint64_t ap0_base,
                                 uint64_t ap1_base, uint64_t ap2_base)
{
    if (dev == NULL) {
        return GPGPU_ERR_ARG;
    }
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP0_BASE_LO, (uint32_t)(ap0_base & 0xFFFFFFFFull));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP0_BASE_HI, (uint32_t)(ap0_base >> 32));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP1_BASE_LO, (uint32_t)(ap1_base & 0xFFFFFFFFull));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP1_BASE_HI, (uint32_t)(ap1_base >> 32));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP2_BASE_LO, (uint32_t)(ap2_base & 0xFFFFFFFFull));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_AP2_BASE_HI, (uint32_t)(ap2_base >> 32));
    return gpgpu_fpga_get_apertures(dev, NULL, NULL, NULL);
}

int gpgpu_fpga_translate(const gpgpu_fpga_t *dev, uint64_t gpu_addr, uint64_t *phys_out)
{
    if (dev == NULL || phys_out == NULL) {
        return GPGPU_ERR_ARG;
    }
    if (gpu_addr >= dev->ap0_base && gpu_addr - dev->ap0_base < dev->ap0_bytes) {
        *phys_out = gpu_addr - dev->ap0_base;
        return GPGPU_OK;
    }
    if (gpu_addr >= dev->ap1_base && gpu_addr - dev->ap1_base < dev->ap1_bytes) {
        *phys_out = dev->ap0_bytes + (gpu_addr - dev->ap1_base);
        return GPGPU_OK;
    }
    if (gpu_addr >= dev->ap2_base && gpu_addr - dev->ap2_base < dev->ap2_bytes) {
        *phys_out = dev->ap0_bytes + dev->ap1_bytes + (gpu_addr - dev->ap2_base);
        return GPGPU_OK;
    }
    return GPGPU_ERR_RANGE;
}

uint64_t gpgpu_fpga_phys_bytes(const gpgpu_fpga_t *dev)
{
    if (dev == NULL) {
        return 0;
    }
    return dev->ap0_bytes + dev->ap1_bytes + dev->ap2_bytes;
}

uint64_t gpgpu_fpga_phys_high_water(const gpgpu_fpga_t *dev)
{
    if (dev == NULL) {
        return 0;
    }
    return dev->phys_high_water;
}

/* ------------------------------------------------------------------ */
/* Host window access                                                 */
/* ------------------------------------------------------------------ */

static int win_place(const gpgpu_fpga_t *dev, uint64_t phys, uint64_t *win_base_out)
{
    uint64_t total = gpgpu_fpga_phys_bytes(dev);
    uint64_t wb = phys & ~(uint64_t)(GPGPU_WINDOW_ALIGN - 1u);

    if (total < GPGPU_WINDOW_BYTES) {
        return GPGPU_ERR_RANGE;
    }
    if (wb + GPGPU_WINDOW_BYTES > total) {
        wb = (total - GPGPU_WINDOW_BYTES) & ~(uint64_t)(GPGPU_WINDOW_ALIGN - 1u);
    }
    if (phys < wb || phys >= wb + GPGPU_WINDOW_BYTES) {
        return GPGPU_ERR_RANGE;
    }
    *win_base_out = wb;
    return GPGPU_OK;
}

static void win_set_base(gpgpu_fpga_t *dev, uint64_t win_base)
{
    gpgpu_fpga_reg_write(dev, GPGPU_REG_WIN_BASE_LO,
                         (uint32_t)(win_base & 0xFFFFFFFFull));
    gpgpu_fpga_reg_write(dev, GPGPU_REG_WIN_BASE_HI, (uint32_t)(win_base >> 32));
}

#ifdef GPGPU_FPGA_QDMA
/* QDMA memory-mapped mode: the AXI address is the file offset, a write is a
 * host to card transfer and a read is a card to host transfer.  Short counts
 * are resumed at the address that follows, so nothing is silently dropped. */
static int dma_xfer(gpgpu_fpga_t *dev, uint64_t phys, void *buf, size_t bytes,
                    int to_device)
{
    size_t done = 0;

    while (done < bytes) {
        size_t chunk = bytes - done;
        off_t addr = (off_t)(dev->dma_base + phys + (uint64_t)done);
        ssize_t n;

        if ((uint64_t)chunk > dev->dma_chunk) {
            chunk = (size_t)dev->dma_chunk;
        }
        if (lseek(dev->dma_fd, addr, SEEK_SET) == (off_t)-1) {
            fprintf(stderr, "gpgpu: lseek to 0x%llx on the QDMA device failed: %s\n",
                    (unsigned long long)addr, strerror(errno));
            return GPGPU_ERR_IO;
        }
        if (to_device) {
            n = write(dev->dma_fd, (const unsigned char *)buf + done, chunk);
        } else {
            n = read(dev->dma_fd, (unsigned char *)buf + done, chunk);
        }
        if (n < 0) {
            fprintf(stderr, "gpgpu: QDMA %s at 0x%llx failed: %s\n",
                    to_device ? "write" : "read", (unsigned long long)addr,
                    strerror(errno));
            return GPGPU_ERR_IO;
        }
        if (n == 0) {
            fprintf(stderr, "gpgpu: QDMA %s at 0x%llx returned no data\n",
                    to_device ? "write" : "read", (unsigned long long)addr);
            return GPGPU_ERR_IO;
        }
        done += (size_t)n;
    }
    return GPGPU_OK;
}
#endif /* GPGPU_FPGA_QDMA */

static int phys_write_words(gpgpu_fpga_t *dev, uint64_t phys, const uint32_t *words,
                            size_t nwords)
{
    size_t done = 0;

#ifdef GPGPU_FPGA_QDMA
    if (dev->backend == GPGPU_BACKEND_QDMA) {
        int rc;

        /* The window path bounds the transfer through win_place(); the QDMA
         * path has no such guard, so the aperture budget is checked here. */
        if (phys + (uint64_t)nwords * 4u > gpgpu_fpga_phys_bytes(dev)) {
            return GPGPU_ERR_RANGE;
        }
        rc = dma_xfer(dev, phys, (void *)(uintptr_t)words, nwords * 4u, 1);

        if (rc == GPGPU_OK &&
            phys + (uint64_t)nwords * 4u > dev->phys_high_water) {
            dev->phys_high_water = phys + (uint64_t)nwords * 4u;
        }
        return rc;
    }
#endif

    while (done < nwords) {
        uint64_t p = phys + (uint64_t)done * 4u;
        uint64_t win_base = 0;
        uint64_t avail;
        size_t chunk;

        if (win_place(dev, p, &win_base) != GPGPU_OK) {
            return GPGPU_ERR_RANGE;
        }
        avail = (win_base + GPGPU_WINDOW_BYTES) - p;
        chunk = (size_t)((uint64_t)(nwords - done) < avail / 4u ? (uint64_t)(nwords - done)
                                                               : avail / 4u);
        if (chunk == 0u) {
            return GPGPU_ERR_RANGE;
        }
        win_set_base(dev, win_base);
        {
            size_t i;
            for (i = 0; i < chunk; i++) {
                uint32_t off = GPGPU_WINDOW_OFFSET +
                               (uint32_t)((p - win_base) + (uint64_t)i * 4u);
                gpgpu_fpga_reg_write(dev, off, words[done + i]);
            }
        }
        if (p + chunk * 4u > dev->phys_high_water) {
            dev->phys_high_water = p + chunk * 4u;
        }
        done += chunk;
    }
    return GPGPU_OK;
}

static int phys_read_words(gpgpu_fpga_t *dev, uint64_t phys, uint32_t *words,
                           size_t nwords)
{
    size_t done = 0;

#ifdef GPGPU_FPGA_QDMA
    if (dev->backend == GPGPU_BACKEND_QDMA) {
        if (phys + (uint64_t)nwords * 4u > gpgpu_fpga_phys_bytes(dev)) {
            return GPGPU_ERR_RANGE;
        }
        return dma_xfer(dev, phys, (void *)words, nwords * 4u, 0);
    }
#endif

    while (done < nwords) {
        uint64_t p = phys + (uint64_t)done * 4u;
        uint64_t win_base = 0;
        uint64_t avail;
        size_t chunk;

        if (win_place(dev, p, &win_base) != GPGPU_OK) {
            return GPGPU_ERR_RANGE;
        }
        avail = (win_base + GPGPU_WINDOW_BYTES) - p;
        chunk = (size_t)((uint64_t)(nwords - done) < avail / 4u ? (uint64_t)(nwords - done)
                                                               : avail / 4u);
        if (chunk == 0u) {
            return GPGPU_ERR_RANGE;
        }
        win_set_base(dev, win_base);
        {
            size_t i;
            for (i = 0; i < chunk; i++) {
                uint32_t off = GPGPU_WINDOW_OFFSET +
                               (uint32_t)((p - win_base) + (uint64_t)i * 4u);
                words[done + i] = gpgpu_fpga_reg_read(dev, off);
            }
        }
        done += chunk;
    }
    return GPGPU_OK;
}

int gpgpu_fpga_phys_h2c(gpgpu_fpga_t *dev, uint64_t phys, const void *src, size_t bytes)
{
    if (dev == NULL || src == NULL) {
        return GPGPU_ERR_ARG;
    }
    if ((phys & 3u) != 0u || (bytes & 3u) != 0u) {
        return GPGPU_ERR_ARG;
    }
    return phys_write_words(dev, phys, (const uint32_t *)src, bytes / 4u);
}

int gpgpu_fpga_phys_c2h(gpgpu_fpga_t *dev, void *dst, uint64_t phys, size_t bytes)
{
    if (dev == NULL || dst == NULL) {
        return GPGPU_ERR_ARG;
    }
    if ((phys & 3u) != 0u || (bytes & 3u) != 0u) {
        return GPGPU_ERR_ARG;
    }
    return phys_read_words(dev, phys, (uint32_t *)dst, bytes / 4u);
}

int gpgpu_fpga_h2c(gpgpu_fpga_t *dev, uint64_t gpu_addr, const void *src, size_t bytes)
{
    uint64_t phys = 0;
    int rc;

    if (dev == NULL || src == NULL) {
        return GPGPU_ERR_ARG;
    }
    if ((gpu_addr & 3u) != 0u || (bytes & 3u) != 0u) {
        return GPGPU_ERR_ARG;
    }
    rc = gpgpu_fpga_translate(dev, gpu_addr, &phys);
    if (rc != GPGPU_OK) {
        return rc;
    }
    if (phys + (uint64_t)bytes > gpgpu_fpga_phys_bytes(dev)) {
        return GPGPU_ERR_RANGE;
    }
    return phys_write_words(dev, phys, (const uint32_t *)src, bytes / 4u);
}

int gpgpu_fpga_c2h(gpgpu_fpga_t *dev, void *dst, uint64_t gpu_addr, size_t bytes)
{
    uint64_t phys = 0;
    int rc;

    if (dev == NULL || dst == NULL) {
        return GPGPU_ERR_ARG;
    }
    if ((gpu_addr & 3u) != 0u || (bytes & 3u) != 0u) {
        return GPGPU_ERR_ARG;
    }
    rc = gpgpu_fpga_translate(dev, gpu_addr, &phys);
    if (rc != GPGPU_OK) {
        return rc;
    }
    if (phys + (uint64_t)bytes > gpgpu_fpga_phys_bytes(dev)) {
        return GPGPU_ERR_RANGE;
    }
    return phys_read_words(dev, phys, (uint32_t *)dst, bytes / 4u);
}

/* ------------------------------------------------------------------ */
/* Device memory allocation                                           */
/* ------------------------------------------------------------------ */

int gpgpu_fpga_dev_alloc(gpgpu_fpga_t *dev, uint64_t size, uint64_t *gpu_addr_out)
{
    uint64_t cursor;

    if (dev == NULL || gpu_addr_out == NULL || size == 0u) {
        return GPGPU_ERR_ARG;
    }
    cursor = dev->alloc_cursor;
    if (size > dev->ap0_bytes || cursor > dev->ap0_bytes - size) {
        return GPGPU_ERR_RANGE;
    }
    dev->alloc_cursor = cursor + size;
    *gpu_addr_out = dev->ap0_base + cursor;
    return GPGPU_OK;
}

int gpgpu_fpga_dev_free(gpgpu_fpga_t *dev, uint64_t gpu_addr, uint64_t size)
{
    if (dev == NULL) {
        return GPGPU_ERR_ARG;
    }
    if (gpu_addr < dev->ap0_base) {
        return GPGPU_ERR_ARG;
    }
    /* The allocator is a bump allocator: only the last block can be released. */
    if (dev->ap0_base + dev->alloc_cursor != gpu_addr + size) {
        return GPGPU_ERR_ARG;
    }
    dev->alloc_cursor -= size;
    return GPGPU_OK;
}

/* ------------------------------------------------------------------ */
/* Launch and completion                                              */
/* ------------------------------------------------------------------ */

int gpgpu_fpga_launch(gpgpu_fpga_t *dev, const gpgpu_fpga_launch_t *cmd)
{
    int rc;

    if (dev == NULL) {
        return GPGPU_ERR_ARG;
    }
    if (cmd != NULL) {
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_STARTUP_ADDR_LO,
                                  (uint32_t)(cmd->entry & 0xFFFFFFFFull));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_STARTUP_ADDR_HI,
                                  (uint32_t)(cmd->entry >> 32));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_KERNEL_ENTRY_LO,
                                  (uint32_t)(cmd->entry & 0xFFFFFFFFull));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_KERNEL_ENTRY_HI,
                                  (uint32_t)(cmd->entry >> 32));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_STARTUP_ARG_LO,
                                  (uint32_t)(cmd->kargs & 0xFFFFFFFFull));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_STARTUP_ARG_HI,
                                  (uint32_t)(cmd->kargs >> 32));
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_BLOCK_DIM_X, cmd->block[0]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_BLOCK_DIM_Y, cmd->block[1]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_BLOCK_DIM_Z, cmd->block[2]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_GRID_DIM_X, cmd->grid[0]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_GRID_DIM_Y, cmd->grid[1]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_GRID_DIM_Z, cmd->grid[2]);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_LMEM_SIZE, cmd->lmem);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_BLOCK_SIZE, 0u);
        if (rc != GPGPU_OK) {
            return rc;
        }
        rc = gpgpu_fpga_dcr_write(dev, GPGPU_DCR_ENTRY_WARPS, cmd->entry_warps);
        if (rc != GPGPU_OK) {
            return rc;
        }
    }
    gpgpu_fpga_reg_write(dev, GPGPU_REG_LAUNCH, 1u);
    return GPGPU_OK;
}

int gpgpu_fpga_wait(gpgpu_fpga_t *dev, uint32_t timeout_ms)
{
    uint64_t spins = 0;
    uint64_t limit = (uint64_t)(timeout_ms ? timeout_ms : 1u) * 1000ull;

    if (dev == NULL) {
        return GPGPU_ERR_ARG;
    }
    for (;;) {
        uint32_t status = gpgpu_fpga_reg_read(dev, GPGPU_REG_STATUS);

        if ((status & GPGPU_ST_BUSY) == 0u) {
            if ((status & GPGPU_ST_HALTED) != 0u) {
                return GPGPU_ERR_HALTED;
            }
            return GPGPU_OK;
        }
        if (dev->backend == GPGPU_BACKEND_SIM && dev->sim != NULL) {
            sim_tick(dev->sim, dev->sim->step_per_poll);
        }
        spins++;
        if (spins > limit) {
            return GPGPU_ERR_TIMEOUT;
        }
    }
}

int gpgpu_fpga_result(gpgpu_fpga_t *dev, gpgpu_fpga_result_t *out)
{
    if (dev == NULL || out == NULL) {
        return GPGPU_ERR_ARG;
    }
    memset(out, 0, sizeof(*out));
    out->status = gpgpu_fpga_reg_read(dev, GPGPU_REG_STATUS);
    out->err_code = gpgpu_fpga_reg_read(dev, GPGPU_REG_ERR_CODE);
    out->err_pc = gpgpu_fpga_reg_read64(dev, GPGPU_REG_ERR_PC_LO, GPGPU_REG_ERR_PC_HI);
    out->err_instr = gpgpu_fpga_reg_read(dev, GPGPU_REG_ERR_INSTR);
    out->cta_done = gpgpu_fpga_reg_read(dev, GPGPU_REG_CTA_DONE);
    out->mem_err_cnt = gpgpu_fpga_reg_read(dev, GPGPU_REG_MEM_ERR_CNT);
    out->mcycle = gpgpu_fpga_reg_read64(dev, GPGPU_REG_MCYCLE_LO, GPGPU_REG_MCYCLE_HI);
    out->minstret = gpgpu_fpga_reg_read64(dev, GPGPU_REG_MINSTRET_LO, GPGPU_REG_MINSTRET_HI);
    return GPGPU_OK;
}

int gpgpu_fpga_pmu_read(gpgpu_fpga_t *dev, uint32_t sel, uint32_t *value)
{
    if (dev == NULL || value == NULL) {
        return GPGPU_ERR_ARG;
    }
    gpgpu_fpga_reg_write(dev, GPGPU_REG_PMU_SEL, sel & 0xFu);
    *value = gpgpu_fpga_reg_read(dev, GPGPU_REG_PMU_DATA);
    return GPGPU_OK;
}
