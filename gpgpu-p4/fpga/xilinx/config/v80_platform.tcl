# =============================================================================
# v80_platform.tcl -- SUPERSEDED.
#
# This file used to be the template for the real GPU platform.  It referenced
# rtl/top/gpgpu_top.sv and TOP_MODULE "gpgpu_top", neither of which exists:
# the device top level of this project is rtl/top/gpu_top.sv (module gpu_top)
# and the FPGA top level is fpga/xilinx/rtl/gpgpu_platform_top.sv.
#
# It has been replaced by two real configurations:
#
#   v80_gpu_uram.tcl  on-chip URAM device memory, on-chip stand-in host.
#                     Buildable today: scripts/build_fpga.sh --platform uram
#   v80_gpu_aved.tcl  AMD AVED platform, PCIe + DDR4.  Prepared, not runnable.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

error "v80_platform.tcl is superseded - use fpga/xilinx/config/v80_gpu_uram.tcl or v80_gpu_aved.tcl"
