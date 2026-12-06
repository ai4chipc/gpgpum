/* Copyright (c) 2026 Independent GPGPU Project
 *
 * gpgpu_board_probe.c -- bring-up probe of the GPU inside the AVED shell.
 *
 * It answers the three questions that have to be settled on the card itself
 * before a kernel is worth launching:
 *
 *   1. does the register block answer, and with which capabilities,
 *   2. does the QDMA path reach the HBM the GPU uses, i.e. does a pattern
 *      written at one physical offset come back unchanged, and does a second,
 *      non-overlapping offset stay independent of the first,
 *   3. how fast is the host to device and device to host path.
 *
 * The probe does not launch a kernel, so a PASS here says nothing about the
 * RTL: it only says that the shell, the NoC address map and the DMA path work.
 */

#include "gpgpu_fpga_host.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define PROBE_OFFSET_A 0x00001000ull

static double now_ms(void)
{
    struct timespec ts;

    if (clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
        return 0.0;
    }
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec / 1.0e6;
}

static void fill_pattern(uint32_t *words, size_t count, uint32_t seed)
{
    size_t i;

    for (i = 0; i < count; i++) {
        words[i] = seed + (uint32_t)(i * 2654435761u);
    }
}

static void usage(const char *argv0)
{
    printf("usage: %s [options]\n"
           "\n"
           "  --backend qdma|mmio|sim  backend to use (default: qdma)\n"
           "  --bar-res PATH           qdma: sysfs BAR file of PF1\n"
           "  --dma-dev PATH           qdma: QDMA character device\n"
           "  --dma-base HEX           qdma: AXI address of physical memory 0\n"
           "  --dma-chunk HEX          qdma: bytes per read()/write()\n"
           "  --bytes HEX              size of the throughput transfer\n"
           "                           (default 0x100000)\n"
           "  --no-dma                 skip the device memory tests\n",
           argv0);
}

int main(int argc, char **argv)
{
    gpgpu_fpga_cfg_t cfg;
    gpgpu_fpga_t *dev = NULL;
    gpgpu_backend_t backend = GPGPU_BACKEND_QDMA;
    uint64_t bytes = 0x100000ull;
    int do_dma = 1;
    int failures = 0;
    int i;
    int rc;

    gpgpu_fpga_cfg_defaults(&cfg);

    for (i = 1; i < argc; i++) {
        const char *a = argv[i];

        if (strcmp(a, "--backend") == 0 && i + 1 < argc) {
            i++;
            if (strcmp(argv[i], "sim") == 0) {
                backend = GPGPU_BACKEND_SIM;
            } else if (strcmp(argv[i], "mmio") == 0) {
                backend = GPGPU_BACKEND_MMIO;
            } else if (strcmp(argv[i], "qdma") == 0) {
                backend = GPGPU_BACKEND_QDMA;
            } else {
                fprintf(stderr, "unknown backend %s\n", argv[i]);
                return 2;
            }
        } else if (strcmp(a, "--bar-res") == 0 && i + 1 < argc) {
            cfg.bar_res = argv[++i];
        } else if (strcmp(a, "--dma-dev") == 0 && i + 1 < argc) {
            cfg.dma_dev = argv[++i];
        } else if (strcmp(a, "--dma-base") == 0 && i + 1 < argc) {
            cfg.dma_base = strtoull(argv[++i], NULL, 0);
        } else if (strcmp(a, "--dma-chunk") == 0 && i + 1 < argc) {
            cfg.dma_chunk = strtoull(argv[++i], NULL, 0);
        } else if (strcmp(a, "--bytes") == 0 && i + 1 < argc) {
            bytes = strtoull(argv[++i], NULL, 0);
        } else if (strcmp(a, "--no-dma") == 0) {
            do_dma = 0;
        } else if (strcmp(a, "--help") == 0 || strcmp(a, "-h") == 0) {
            usage(argv[0]);
            return 0;
        } else {
            fprintf(stderr, "unknown option %s\n", a);
            usage(argv[0]);
            return 2;
        }
    }

    cfg.backend = backend;

    printf("=========================================================\n");
    printf(" gpgpu_board_probe\n");
    printf("=========================================================\n");

    rc = gpgpu_fpga_open(&dev, &cfg);
    if (rc != GPGPU_OK) {
        fprintf(stderr, "cannot open the device: %s\n", gpgpu_strerror(rc));
        return 1;
    }
    printf("[info] backend %s\n", gpgpu_fpga_backend_name(dev));

    /* ---- 1. register block ---------------------------------------------- */
    {
        uint32_t caps0 = gpgpu_fpga_reg_read(dev, GPGPU_REG_CAPS0);
        uint32_t caps1 = gpgpu_fpga_reg_read(dev, GPGPU_REG_CAPS1);
        uint32_t before = gpgpu_fpga_reg_read(dev, GPGPU_REG_SCRATCH);

        printf("[reg] MAGIC   0x%08x\n", gpgpu_fpga_reg_read(dev, GPGPU_REG_MAGIC));
        printf("[reg] VERSION 0x%08x\n", gpgpu_fpga_reg_read(dev, GPGPU_REG_VERSION));
        printf("[reg] CAPS0   0x%08x  cores %u warps %u threads %u lanes %u\n", caps0,
               caps0 & 0xFFu, (caps0 >> 8) & 0xFFu, (caps0 >> 16) & 0xFFu,
               (caps0 >> 24) & 0xFFu);
        printf("[reg] CAPS1   0x%08x  beat bytes %u pmu events %u\n", caps1,
               caps1 & 0xFFu, (caps1 >> 8) & 0xFFu);

        gpgpu_fpga_reg_write(dev, GPGPU_REG_SCRATCH, 0xA5A5F00Du);
        {
            uint32_t after = gpgpu_fpga_reg_read(dev, GPGPU_REG_SCRATCH);

            if (after != 0xA5A5F00Du) {
                printf("[reg] FAIL scratch wrote 0xA5A5F00D read 0x%08x\n", after);
                failures++;
            } else {
                printf("[reg] PASS scratch read/write (was 0x%08x)\n", before);
            }
        }
        gpgpu_fpga_reg_write(dev, GPGPU_REG_SCRATCH, before);
    }

    {
        gpgpu_aperture_t ap0, ap1, ap2;

        if (gpgpu_fpga_get_apertures(dev, &ap0, &ap1, &ap2) != GPGPU_OK) {
            printf("[reg] FAIL cannot read the apertures\n");
            failures++;
        } else {
            printf("[reg] aperture 0: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
                   (unsigned long long)ap0.base,
                   (unsigned long long)(ap0.base + ap0.bytes),
                   (unsigned long long)ap0.bytes);
            printf("[reg] aperture 1: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
                   (unsigned long long)ap1.base,
                   (unsigned long long)(ap1.base + ap1.bytes),
                   (unsigned long long)ap1.bytes);
            printf("[reg] aperture 2: gpu 0x%llx .. 0x%llx (%llu bytes)\n",
                   (unsigned long long)ap2.base,
                   (unsigned long long)(ap2.base + ap2.bytes),
                   (unsigned long long)ap2.bytes);
            printf("[reg] physical device memory %llu bytes\n",
                   (unsigned long long)gpgpu_fpga_phys_bytes(dev));
        }
    }

    /* ---- 2. device memory ----------------------------------------------- */
    if (do_dma) {
        uint64_t phys_bytes = gpgpu_fpga_phys_bytes(dev);
        uint64_t off_a = 0;
        uint64_t off_b = 0;
        uint32_t *tx = NULL;
        uint32_t *rx = NULL;
        size_t words = (size_t)(bytes / 4u);

        if (bytes == 0u || (bytes & 3u) != 0u ||
            PROBE_OFFSET_A + 2u * bytes > phys_bytes) {
            printf("[dma] SKIP %llu bytes do not fit into %llu bytes of device\n"
                   " memory\n", (unsigned long long)bytes,
                   (unsigned long long)phys_bytes);
        } else {
            tx = (uint32_t *)malloc(bytes);
            rx = (uint32_t *)malloc(bytes);
            if (tx == NULL || rx == NULL) {
                printf("[dma] FAIL cannot allocate the transfer buffers\n");
                failures++;
            } else {
                /* Two windows that do not overlap: B starts where A ends, so
                 * the only way a write at B can disturb A is if the two
                 * offsets alias.  A is read back twice, before and after B is
                 * written, so independence is measured and not assumed. */
                off_a = PROBE_OFFSET_A;
                off_b = PROBE_OFFSET_A + bytes;

                fill_pattern(tx, words, 0x11111111u);
                if (gpgpu_fpga_phys_h2c(dev, off_a, tx, (size_t)bytes)
                        != GPGPU_OK) {
                    printf("[dma] FAIL cannot write 0x%llx\n",
                           (unsigned long long)off_a);
                    failures++;
                }

                memset(rx, 0, (size_t)bytes);
                if (gpgpu_fpga_phys_c2h(dev, rx, off_a, (size_t)bytes)
                        != GPGPU_OK) {
                    printf("[dma] FAIL cannot read 0x%llx\n",
                           (unsigned long long)off_a);
                    failures++;
                } else {
                    fill_pattern(tx, words, 0x11111111u);
                    if (memcmp(tx, rx, (size_t)bytes) != 0) {
                        size_t k;

                        for (k = 0; k < words; k++) {
                            if (tx[k] != rx[k]) {
                                break;
                            }
                        }
                        printf("[dma] FAIL offset 0x%llx word %zu: wrote 0x%08x"
                               " read 0x%08x\n",
                               (unsigned long long)off_a, k, tx[k], rx[k]);
                        failures++;
                    } else {
                        printf("[dma] PASS %llu bytes at 0x%llx read back\n",
                               (unsigned long long)bytes,
                               (unsigned long long)off_a);
                    }
                }

                fill_pattern(tx, words, 0x33333333u);
                if (gpgpu_fpga_phys_h2c(dev, off_b, tx, (size_t)bytes)
                        != GPGPU_OK) {
                    printf("[dma] FAIL cannot write 0x%llx\n",
                           (unsigned long long)off_b);
                    failures++;
                }

                memset(rx, 0, (size_t)bytes);
                if (gpgpu_fpga_phys_c2h(dev, rx, off_b, (size_t)bytes)
                        != GPGPU_OK) {
                    printf("[dma] FAIL cannot read 0x%llx\n",
                           (unsigned long long)off_b);
                    failures++;
                } else {
                    fill_pattern(tx, words, 0x33333333u);
                    if (memcmp(tx, rx, (size_t)bytes) != 0) {
                        printf("[dma] FAIL offset 0x%llx does not hold its own"
                               " pattern\n",
                               (unsigned long long)off_b);
                        failures++;
                    } else {
                        printf("[dma] PASS %llu bytes at 0x%llx read back\n",
                               (unsigned long long)bytes,
                               (unsigned long long)off_b);
                    }
                }

                /* A must still hold its own pattern after B was written. */
                memset(rx, 0, (size_t)bytes);
                if (gpgpu_fpga_phys_c2h(dev, rx, off_a, (size_t)bytes)
                        != GPGPU_OK) {
                    printf("[dma] FAIL cannot re-read 0x%llx\n",
                           (unsigned long long)off_a);
                    failures++;
                } else {
                    fill_pattern(tx, words, 0x11111111u);
                    if (memcmp(tx, rx, (size_t)bytes) != 0) {
                        size_t k;

                        for (k = 0; k < words; k++) {
                            if (tx[k] != rx[k]) {
                                break;
                            }
                        }
                        printf("[dma] FAIL offset 0x%llx word %zu changed after"
                               " 0x%llx was written: the two offsets alias"
                               " (wrote 0x%08x read 0x%08x)\n",
                               (unsigned long long)off_a, k,
                               (unsigned long long)off_b, tx[k], rx[k]);
                        failures++;
                    } else {
                        printf("[dma] PASS 0x%llx and 0x%llx are independent:"
                               " 0x%llx still holds its own pattern after"
                               " 0x%llx was written\n",
                               (unsigned long long)off_a,
                               (unsigned long long)off_b,
                               (unsigned long long)off_a,
                               (unsigned long long)off_b);
                    }
                }

                /* ---- 3. throughput -------------------------------------- */
                {
                    double t0 = now_ms();
                    double t1;
                    double t2;
                    int ok = 1;

                    fill_pattern(tx, words, 0x55555555u);
                    if (gpgpu_fpga_phys_h2c(dev, PROBE_OFFSET_A, tx,
                                             (size_t)bytes) != GPGPU_OK) {
                        ok = 0;
                    }
                    t1 = now_ms();
                    memset(rx, 0, (size_t)bytes);
                    if (ok && gpgpu_fpga_phys_c2h(dev, rx, PROBE_OFFSET_A,
                                                  (size_t)bytes) != GPGPU_OK) {
                        ok = 0;
                    }
                    t2 = now_ms();
                    if (!ok) {
                        printf("[dma] FAIL the throughput transfer failed\n");
                        failures++;
                    } else {
                        double mib = (double)bytes / (1024.0 * 1024.0);

                        printf("[perf] host->device %llu bytes in %.3f ms"
                               " (%.2f MiB/s)\n",
                               (unsigned long long)bytes, t1 - t0,
                               (t1 > t0) ? mib / ((t1 - t0) / 1000.0) : 0.0);
                        printf("[perf] device->host %llu bytes in %.3f ms"
                               " (%.2f MiB/s)\n",
                               (unsigned long long)bytes, t2 - t1,
                               (t2 > t1) ? mib / ((t2 - t1) / 1000.0) : 0.0);
                        if (memcmp(tx, rx, (size_t)bytes) != 0) {
                            printf("[perf] FAIL the throughput payload came\n"
                                   " back changed\n");
                            failures++;
                        }
                    }
                }
            }
        }
        free(tx);
        free(rx);
    }

    gpgpu_fpga_close(dev);

    if (failures == 0) {
        printf("RESULT: PROBE-PASS\n");
        return 0;
    }
    printf("RESULT: PROBE-FAIL failures=%d\n", failures);
    return 1;
}