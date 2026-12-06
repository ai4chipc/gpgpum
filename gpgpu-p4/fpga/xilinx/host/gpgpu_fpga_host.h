/* Copyright (c) 2026 Independent GPGPU Project
 *
 * gpgpu_fpga_host.h -- host side driver for the Xilinx Alveo V80 GPU card.
 *
 * The FPGA top level exposes an AXI4-Lite slave (32-bit data, 16-bit byte
 * address) with the register map below.  The map is FIXED by the RTL; this
 * header mirrors it byte for byte and must be kept in sync with
 * fpga/xilinx/rtl/ (top level) and with sim/verilator/tb/gpu_tb.sv (the DCR
 * addresses).
 *
 * Three backends are selected at run time:
 *
 *   GPGPU_BACKEND_QDMA  real board, the path the AVED shell offers.  The
 *                       register block is mapped from the sysfs BAR file of
 *                       PF1 (/sys/bus/pci/devices/<bdf>/resource4, no root
 *                       needed) and device memory is moved with the QDMA
 *                       character device (/dev/qdma15001-MM-0, lseek() carries
 *                       the AXI address).  Only compiled in when
 *                       GPGPU_FPGA_QDMA is defined.
 *   GPGPU_BACKEND_MMIO  real board through /dev/mem.  Needs root.  Kept for the
 *                       standalone bring-up flow; the AVED shell has no
 *                       use for it.  Only compiled in when GPGPU_FPGA_MMIO is
 *                       defined.
 *   GPGPU_BACKEND_SIM   in-process model of the register block and of the
 *                       device memory.  It is NOT an RTL simulation and it
 *                       executes no kernel; it only exists so that the host
 *                       code paths can be exercised without a board.
 *
 * The AVED build fixes the memory backend of gpgpu_fpga_top to the AXI4 master
 * (MEM_BACKEND_AXI = 1), which ties the 60 KiB host window of the register map
 * off: h_req_ready and h_rsp_valid are constant 0 in that configuration.  The
 * qdma backend therefore moves device memory over QDMA and never touches the
 * window; gpgpu_fpga_h2c() / gpgpu_fpga_c2h() keep their signatures and their
 * aperture translation, only the transport changes.
 */

#ifndef GPGPU_FPGA_HOST_H
#define GPGPU_FPGA_HOST_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* ------------------------------------------------------------------ */
/* Register map: byte offsets in the AXI4-Lite register block.        */
/* ------------------------------------------------------------------ */
#define GPGPU_REG_MAGIC           0x000u   /* RO  0x47505531 "GPU1"        */
#define GPGPU_REG_VERSION         0x004u   /* RO  0x00010000               */
#define GPGPU_REG_CAPS0           0x008u   /* RO  cores|warps|threads|lane */
#define GPGPU_REG_CAPS1           0x00Cu   /* RO  beat bytes|pmu events    */
#define GPGPU_REG_SCRATCH         0x010u   /* RW  scratch                  */
#define GPGPU_REG_CTRL            0x014u   /* RW  reset|pmu_clear|launch  */
#define GPGPU_REG_STATUS          0x018u   /* RO  status bits              */
#define GPGPU_REG_DCR_ADDR        0x01Cu   /* RW  [11:0]                   */
#define GPGPU_REG_DCR_DATA        0x020u   /* RW  write issues one DCR write */
#define GPGPU_REG_PMU_SEL         0x024u   /* RW  [3:0]                    */
#define GPGPU_REG_PMU_DATA        0x028u   /* RO  32 bit counter           */
#define GPGPU_REG_CTA_DONE        0x02Cu   /* RO  32 bit                   */
#define GPGPU_REG_ERR_CODE        0x030u   /* RO                           */
#define GPGPU_REG_ERR_PC_LO       0x034u   /* RO                           */
#define GPGPU_REG_ERR_PC_HI       0x038u   /* RO                           */
#define GPGPU_REG_ERR_INSTR       0x03Cu   /* RO                           */
#define GPGPU_REG_MCYCLE_LO       0x040u   /* RO  latches the high half    */
#define GPGPU_REG_MCYCLE_HI       0x044u   /* RO  returns the latched half */
#define GPGPU_REG_MINSTRET_LO     0x048u   /* RO  latches the high half    */
#define GPGPU_REG_MINSTRET_HI     0x04Cu   /* RO  returns the latched half */
#define GPGPU_REG_AP0_BASE_LO     0x050u   /* RW  GPU address of aperture 0 */
#define GPGPU_REG_AP0_BASE_HI     0x054u   /* RW                           */
#define GPGPU_REG_AP0_BYTES_LO    0x058u   /* RO  size of aperture 0       */
#define GPGPU_REG_AP0_BYTES_HI    0x05Cu   /* RO                           */
#define GPGPU_REG_AP1_BASE_LO     0x060u   /* RW  GPU address of aperture 1 */
#define GPGPU_REG_AP1_BASE_HI     0x064u   /* RW                           */
#define GPGPU_REG_AP1_BYTES_LO    0x068u   /* RO  size of aperture 1       */
#define GPGPU_REG_AP1_BYTES_HI    0x06Cu   /* RO                           */
#define GPGPU_REG_WIN_BASE_LO     0x070u   /* RW  physical offset of the window */
#define GPGPU_REG_WIN_BASE_HI     0x074u   /* RW                           */
#define GPGPU_REG_MEM_ERR_CNT     0x078u   /* RO  accesses with no aperture */
#define GPGPU_REG_AP2_BASE_LO     0x080u   /* RW  GPU address of aperture 2 */
#define GPGPU_REG_AP2_BASE_HI     0x084u   /* RW                           */
#define GPGPU_REG_AP2_BYTES_LO    0x088u   /* RO  size of aperture 2       */
#define GPGPU_REG_AP2_BYTES_HI    0x08Cu   /* RO                           */
#define GPGPU_REG_LAUNCH          0x07Cu   /* WO  write 1 -> launch pulse  */

/* Host window: 0x1000 .. 0xFFFF, 32 bit word accesses at the physical
 * offset WIN_BASE + (addr - 0x1000). */
#define GPGPU_WINDOW_OFFSET       0x1000u
#define GPGPU_WINDOW_BYTES        0xF000u  /* 60 KiB */
#define GPGPU_WINDOW_ALIGN        0x1000u  /* WIN_BASE is 4 KiB aligned    */

/* CTRL bits */
#define GPGPU_CTRL_SRESET         0x1u     /* level: 1 asserts, 0 releases */
#define GPGPU_CTRL_PMU_CLEAR      0x2u     /* pulse                        */
#define GPGPU_CTRL_LAUNCH         0x4u     /* pulse                        */

/* STATUS bits */
#define GPGPU_ST_BUSY             0x0001u
#define GPGPU_ST_HALTED           0x0002u
#define GPGPU_ST_DCR_READY        0x0004u
#define GPGPU_ST_LAUNCH_READY     0x0008u
#define GPGPU_ST_WIN_BUSY         0x0010u
#define GPGPU_ST_MEM_ERR          0x0020u

#define GPGPU_MAGIC_VALUE         0x47505531u
#define GPGPU_VERSION_VALUE       0x00010000u

/* DCR addresses, identical to sim/verilator/tb/gpu_tb.sv */
#define GPGPU_DCR_STARTUP_ADDR_LO 0x010u
#define GPGPU_DCR_STARTUP_ADDR_HI 0x011u
#define GPGPU_DCR_KERNEL_ENTRY_LO 0x012u
#define GPGPU_DCR_KERNEL_ENTRY_HI 0x013u
#define GPGPU_DCR_STARTUP_ARG_LO  0x014u
#define GPGPU_DCR_STARTUP_ARG_HI  0x015u
#define GPGPU_DCR_BLOCK_DIM_X     0x016u
#define GPGPU_DCR_BLOCK_DIM_Y     0x017u
#define GPGPU_DCR_BLOCK_DIM_Z     0x018u
#define GPGPU_DCR_GRID_DIM_X      0x019u
#define GPGPU_DCR_GRID_DIM_Y      0x01Au
#define GPGPU_DCR_GRID_DIM_Z      0x01Bu
#define GPGPU_DCR_LMEM_SIZE       0x01Cu
#define GPGPU_DCR_BLOCK_SIZE      0x01Du
#define GPGPU_DCR_ENTRY_WARPS     0x024u

/* ------------------------------------------------------------------ */
/* Status codes                                                       */
/* ------------------------------------------------------------------ */
#define GPGPU_OK             0
#define GPGPU_ERR_ARG       (-1)   /* bad argument                        */
#define GPGPU_ERR_IO        (-2)   /* open/mmap/read/write failed        */
#define GPGPU_ERR_TIMEOUT   (-3)   /* the GPU did not finish in time      */
#define GPGPU_ERR_RANGE     (-4)   /* address outside both apertures      */
#define GPGPU_ERR_HALTED    (-5)   /* the GPU halted with an error        */
#define GPGPU_ERR_MEM       (-6)   /* the device reported a memory error  */
#define GPGPU_ERR_NOTSUP    (-7)   /* backend not compiled in             */
#define GPGPU_ERR_MAGIC     (-8)   /* wrong MAGIC / VERSION                */
#define GPGPU_ERR_NOTFOUND  (-9)   /* artefact file missing               */
#define GPGPU_ERR_FORMAT    (-10)  /* artefact file malformed              */

const char *gpgpu_strerror(int code);

/* ------------------------------------------------------------------ */
/* Backend selection and configuration                                */
/* ------------------------------------------------------------------ */
typedef enum {
    GPGPU_BACKEND_SIM = 0,
    GPGPU_BACKEND_MMIO = 1,
    GPGPU_BACKEND_QDMA = 2
} gpgpu_backend_t;

/* Defaults of the qdma backend, as measured on the Alveo V80 of this project:
 * PF1 BAR4 carries the 64 KiB register block at offset 0, and the NoC puts
 * HBM0_PC0 at 0x4000000000 in the CPM_PCIE_NOC_0 space that the QDMA master
 * addresses (see address_segments.tsv of the AVED build). */
#define GPGPU_DEFAULT_BAR_RES "/sys/bus/pci/devices/0000:15:00.1/resource4"
#define GPGPU_DEFAULT_DMA_DEV "/dev/qdma15001-MM-0"
#define GPGPU_DEFAULT_DMA_BASE 0x4000000000ull
#define GPGPU_DEFAULT_DMA_CHUNK 0x100000ull   /* 1 MiB per read()/write() */

typedef struct {
    gpgpu_backend_t backend;

    /* mmio backend */
    const char *mem_dev;      /* device node, default "/dev/mem"        */
    const char *bar;          /* PCI BDF of the register BAR, e.g.
                               * "0000:15:00.0"                         */
    uint64_t bar_offset;      /* offset of the register block in the BAR */
    uint64_t bar_length;      /* bytes to map (0 -> 64 KiB default)     */

    /* qdma backend */
    const char *bar_res;      /* sysfs BAR file, default
                               * GPGPU_DEFAULT_BAR_RES                  */
    const char *dma_dev;      /* QDMA char device, default
                               * GPGPU_DEFAULT_DMA_DEV                  */
    uint64_t dma_base;        /* AXI address of physical device memory 0,
                               * default GPGPU_DEFAULT_DMA_BASE          */
    uint64_t dma_chunk;       /* bytes per read()/write(), default 1 MiB */

    /* sim backend (model only) */
    uint64_t ap0_base;
    uint64_t ap0_bytes;
    uint64_t ap1_base;
    uint64_t ap1_bytes;
    uint64_t ap2_base;
    uint64_t ap2_bytes;
    uint32_t sim_cycles;      /* modelled busy duration after a launch  */
    uint32_t sim_cycle_step;  /* modelled cycles advanced per poll      */
    uint32_t num_cores;       /* reported through CAPS0                */
    uint32_t num_warps;
    uint32_t threads_per_warp;
    uint32_t num_lanes;
    uint32_t mem_beat_bytes;
    uint32_t pmu_events;
} gpgpu_fpga_cfg_t;

typedef struct gpgpu_fpga_dev gpgpu_fpga_t;

/* Fills cfg with the defaults: sim backend, AP0 = [0, 4 GiB),
 * AP1 = [0x180000000, 0x180000000 + 16 MiB). */
void gpgpu_fpga_cfg_defaults(gpgpu_fpga_cfg_t *cfg);

/* Opens the device.  Returns GPGPU_OK or a negative status code. */
int gpgpu_fpga_open(gpgpu_fpga_t **out, const gpgpu_fpga_cfg_t *cfg);
void gpgpu_fpga_close(gpgpu_fpga_t *dev);

gpgpu_backend_t gpgpu_fpga_backend(const gpgpu_fpga_t *dev);
const char *gpgpu_fpga_backend_name(const gpgpu_fpga_t *dev);

/* ------------------------------------------------------------------ */
/* Register access helpers                                            */
/* ------------------------------------------------------------------ */
uint32_t gpgpu_fpga_reg_read(gpgpu_fpga_t *dev, uint32_t offset);
void     gpgpu_fpga_reg_write(gpgpu_fpga_t *dev, uint32_t offset, uint32_t value);

/* Writes one DCR: the address goes into DCR_ADDR, the value into DCR_DATA.
 * Waits for STATUS.dcr_ready on both sides of the transfer. */
int gpgpu_fpga_dcr_write(gpgpu_fpga_t *dev, uint16_t dcr_addr, uint32_t value);

/* Reads a 64 bit register pair (lo first, then hi). */
uint64_t gpgpu_fpga_reg_read64(gpgpu_fpga_t *dev, uint32_t offset_lo, uint32_t offset_hi);

/* ------------------------------------------------------------------ */
/* Apertures                                                          */
/* ------------------------------------------------------------------ */
typedef struct {
    uint64_t base;
    uint64_t bytes;
} gpgpu_aperture_t;

/* Re-reads the aperture configuration from the device registers.  Any of the
 * three out parameters may be NULL. */
int gpgpu_fpga_get_apertures(gpgpu_fpga_t *dev, gpgpu_aperture_t *ap0,
                             gpgpu_aperture_t *ap1, gpgpu_aperture_t *ap2);

/* Writes the aperture base addresses (the sizes are read only). */
int gpgpu_fpga_set_aperture_bases(gpgpu_fpga_t *dev, uint64_t ap0_base,
                                 uint64_t ap1_base, uint64_t ap2_base);

/* The address translation the RTL performs.  The host must reproduce it
 * exactly, because the host window addresses PHYSICAL memory:
 *
 *   gpu in AP0 -> phys = gpu - AP0_BASE
 *   gpu in AP1 -> phys = AP0_BYTES + (gpu - AP1_BASE)
 *   gpu in AP2 -> phys = AP0_BYTES + AP1_BYTES + (gpu - AP2_BASE)
 *   otherwise  -> error (MEM_ERR_CNT is incremented by the hardware)
 */
int gpgpu_fpga_translate(const gpgpu_fpga_t *dev, uint64_t gpu_addr, uint64_t *phys_out);

/* Total size of the physical device memory
 * (AP0_BYTES + AP1_BYTES + AP2_BYTES). */
uint64_t gpgpu_fpga_phys_bytes(const gpgpu_fpga_t *dev);

/* Highest physical offset this driver has written.  On the on-chip backend
 * the device memory is URAM (about 16.6 MiB in total, shared with the GPU
 * caches), so this number is what has to fit into that budget. */
uint64_t gpgpu_fpga_phys_high_water(const gpgpu_fpga_t *dev);

/* ------------------------------------------------------------------ */
/* Device memory transfers                                           */
/* ------------------------------------------------------------------ */

/* Allocates size bytes of device memory and returns the GPU address of the
 * allocation.  The block is never freed implicitly; gpgpu_fpga_dev_free()
 * returns it to the allocator. */
int gpgpu_fpga_dev_alloc(gpgpu_fpga_t *dev, uint64_t size, uint64_t *gpu_addr_out);
int gpgpu_fpga_dev_free(gpgpu_fpga_t *dev, uint64_t gpu_addr, uint64_t size);

/* Host to device and device to host.  The address is a GPU address and is
 * translated through the aperture rule above.  The transport is the host
 * window in the mmio and sim backends and QDMA in the qdma backend. */
int gpgpu_fpga_h2c(gpgpu_fpga_t *dev, uint64_t gpu_addr, const void *src, size_t bytes);
int gpgpu_fpga_c2h(gpgpu_fpga_t *dev, void *dst, uint64_t gpu_addr, size_t bytes);

/* Same, but addressed in PHYSICAL device memory (no translation). */
int gpgpu_fpga_phys_h2c(gpgpu_fpga_t *dev, uint64_t phys, const void *src, size_t bytes);
int gpgpu_fpga_phys_c2h(gpgpu_fpga_t *dev, void *dst, uint64_t phys, size_t bytes);

/* ------------------------------------------------------------------ */
/* Launch and completion                                             */
/* ------------------------------------------------------------------ */
typedef struct {
    uint64_t entry;           /* kernel entry address (GPU address)     */
    uint64_t kargs;           /* kernel argument block (GPU address)    */
    uint32_t grid[3];         /* hardware grid dimensions                */
    uint32_t block[3];        /* block dimensions                       */
    uint32_t lmem;            /* local memory bytes per CTA             */
    uint32_t entry_warps;     /* warps a CTA enters with                */
} gpgpu_fpga_launch_t;

/* Programs the DCRs (when cmd is not NULL) and pulses the launch. */
int gpgpu_fpga_launch(gpgpu_fpga_t *dev, const gpgpu_fpga_launch_t *cmd);

/* Waits until STATUS.busy clears.  Returns GPGPU_ERR_TIMEOUT on timeout,
 * GPGPU_ERR_HALTED if the GPU halted. */
int gpgpu_fpga_wait(gpgpu_fpga_t *dev, uint32_t timeout_ms);

/* Reads back the error state of the last run. */
typedef struct {
    uint32_t status;
    uint32_t err_code;
    uint64_t err_pc;
    uint32_t err_instr;
    uint32_t cta_done;
    uint32_t mem_err_cnt;
    uint64_t mcycle;
    uint64_t minstret;
} gpgpu_fpga_result_t;

int gpgpu_fpga_result(gpgpu_fpga_t *dev, gpgpu_fpga_result_t *out);

/* Reads one PMU counter. */
int gpgpu_fpga_pmu_read(gpgpu_fpga_t *dev, uint32_t sel, uint32_t *value);

#ifdef __cplusplus
}
#endif

#endif /* GPGPU_FPGA_HOST_H */
