# Host Driver Plan (how the runtime talks to the card)

Status of this document: **plan** (工程准备完成 / project-prepared).

## 1. What the machine actually provides (verified 2026-12-04)

| Item | State | Detail |
|------|-------|--------|
| `xbutil` / `xbmgmt` (XRT management) | **absent** | not installed; `command -v xbutil` is empty, no `/opt/Xilinx/xrt` |
| `xclbinutil` | present | `/opt/Xilinx/Vitis/2024.1/bin/xclbinutil` and `2024.2/bin/...` |
| XRT kernel driver (`xocl`) | **absent** | no `/dev/xocl*`; `lsmod` shows no `xocl` module |
| QDMA kernel driver (`qdma_pf`) | **loaded** | `/dev/qdma15001-MM-0` exists, `qdma` sysfs tree under `0000:15:00.1/qdma/` |
| DDR4 / HBM board access | available | the card is an Alveo V80 with 2 DDR4 channels (per AVED) |
| Card programming path | available, needs sudo + reboot | `sudo ami_tool cfgmem_program -d 15:00.0 -t primary -i <design>.pdi -p 0` |
| Board PCI device | present | `0000:15:00.0` (10ee:50b4), `0000:15:00.1` (10ee:50b5) |
| Docker | **unusable** | `permission denied` on `/var/run/docker.sock` |

Consequence: the classic XRT flow (`xbutil flash`, `xbutil program`, xclbin
loading) is **not** available on this machine.  The path that demonstrably
worked here before (documented in `~/V80_design/readme.txt` and the
`p20/p28/p31/p34_board_*` directories) is:

```text
1. build the design  ->  <design>.pdi          (Vivado, AMD Versal flow)
2. sudo ami_tool cfgmem_program -d 15:00.0 -t primary -i <design>.pdi -p 0
3. reboot the host                                (the card boots the PDI)
4. DMA    : open /dev/qdma15001-MM-0, lseek() = AXI address, read()/write()
5. MMIO   : open /dev/mem, mmap() the PCIe BAR   (needs root)
```

## 2. What our runtime will use

* **Command / status register block** - our own AXI4-Lite slave
  (`fpga/xilinx/smoke/rtl/smoke_axi_lite.sv` is the bring-up skeleton of it).
  Mapped into the platform address space so that it can be reached over PCIe
  (BAR) and/or over the QDMA AXI window.
* **Bulk data movement** - the QDMA character device `/dev/qdma15001-MM-0`.
  H2C/C2H with the AXI address in `lseek()`.  This is the channel that carries
  kernel arguments and the input/output buffers.
* **Completion signalling** - an interrupt from the platform (the same
  mechanism the previous work needed, see `mmio_control_new.py`), not a polled
  register.

## 3. Deliverables for the software track

The driver is not owned by this track (it belongs to `software/`), but the
interface it has to implement is fixed here:

```text
gpgpu_fpga_open()            -> handle          (open QDMA device + map BAR)
gpgpu_fpga_dev_alloc(size)   -> device pointer  (host pinned buffer)
gpgpu_fpga_h2c(ptr, dev, n)  -> bytes          (DMA host -> card)
gpgpu_fpga_c2h(ptr, dev, n)  -> bytes          (DMA card -> host)
gpgpu_fpga_launch(cmd)       -> status          (write command block, ring doorbell)
gpgpu_fpga_wait(timeout)     -> status          (wait for interrupt)
gpgpu_fpga_close()           -> void
```

## 4. What board level verification needs (and what blocks it)

Required for a real board test of *our* design:

1. a PDI for the GPU design (blocked until the GPU RTL exists),
2. **explicit approval from the lead** to flash the card - flashing is
   `sudo ami_tool cfgmem_program` on the shared board and requires a host
   reboot, so it is not done as part of this task,
3. the host side test programs (VecAdd, Reduction, Shared Memory, GEMM -
   project spec section 11),
4. a DMA path that is known to work: QDMA is loaded and the char device
   exists, so this part is ready.

The blocking items are therefore (1) and (2), not the driver or the board.