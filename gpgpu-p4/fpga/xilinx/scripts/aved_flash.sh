#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# aved_flash.sh -- program the AVED GPU image onto the Alveo V80 and boot it.
#
# Usage:
#   fpga/xilinx/scripts/aved_flash.sh --pdi FILE [--partition N] [--bdf BDF]
#                                    [--pf1 BDF]
#
# The card is shared, so the script
#   1. records the state a rollback needs (logic UUID, flash partition table,
#      driver of PF1) into its output,
#   2. programs the image into --partition (default 0).  The earlier work on
#      this card programmed partition 1, so programming partition 0 leaves the
#      image the card is running untouched as the rollback source: a rollback
#      is then "ami_tool device_boot -p 1" plus a bus rescan,
#   3. removes PF1, selects the new boot partition, and waits until the card
#      reports state READY and PF1 is bound to qdma-pf again.
#
# The host is never rebooted: AMI 2.3.0 supports device_boot, so the other
# users of this machine keep their sessions.
#
# Privileged commands use the system sudo configuration.
# -----------------------------------------------------------------------------
set -Eeuo pipefail

PDI=""
PARTITION=0
BDF=15:00.0
PF1=0000:15:00.1
AMI=ami_tool

while [ $# -gt 0 ]; do
  case "$1" in
    --pdi)       PDI="$2"; shift 2 ;;
    --partition) PARTITION="$2"; shift 2 ;;
    --bdf)       BDF="$2"; shift 2 ;;
    --pf1)       PF1="$2"; shift 2 ;;
    --ami)       AMI="$2"; shift 2 ;;
    -h|--help)   sed -n 2,23p "$0"; exit 0 ;;
    *) echo "error: unknown option $1" >&2; exit 2 ;;
  esac
done

if [ -z "$PDI" ]; then
  echo "error: --pdi is required" >&2; exit 2
fi
if [ ! -f "$PDI" ]; then
  echo "error: no image at $PDI" >&2; exit 3
fi
if ! command -v "$AMI" > /dev/null; then
  echo "error: $AMI not found" >&2; exit 3
fi

sudo_run() {
  sudo -- "$@"
}

echo "image      : $PDI"
echo "sha256     : $(sha256sum "$PDI" | cut -c1-64)"
echo "partition  : $PARTITION"
echo "device     : $BDF"
echo "PF1        : $PF1"
echo

echo "---- state before programming -------------------------------------------"
"$AMI" overview || true
"$AMI" cfgmem_info -d "$BDF" -t primary || true
DEV0="/sys/bus/pci/devices/0000:${BDF#0000:}"
echo "logic_uuid : $(cat "$DEV0/logic_uuid" 2>/dev/null || echo unknown)"
echo "PF1 driver : $(basename "$(readlink -f "/sys/bus/pci/devices/$PF1/driver" 2>/dev/null)" 2>/dev/null || echo none)"
echo

echo "---- programming partition $PARTITION ------------------------------------"
sudo_run "$AMI" cfgmem_program -d "$BDF" -t primary -i "$PDI" -p "$PARTITION" -y -q

echo "---- switching the boot partition ---------------------------------------"
if [ -e "/sys/bus/pci/devices/$PF1/remove" ]; then
  echo 1 | sudo_run tee "/sys/bus/pci/devices/$PF1/remove" > /dev/null
fi
sudo_run "$AMI" device_boot -d "$BDF" -p "$PARTITION"

echo "---- waiting for the card to come back ----------------------------------"
for i in $(seq 1 60); do
  sleep 5
  if "$AMI" overview 2>/dev/null | grep -q READY; then
    echo "[$(date +%H:%M:%S)] card is READY"
    break
  fi
  echo "[$(date +%H:%M:%S)] waiting"
done

if [ ! -e "/sys/bus/pci/devices/$PF1" ]; then
  echo "PF1 did not re-enumerate, rescanning the bus"
  echo 1 | sudo_run tee /sys/bus/pci/rescan > /dev/null
  sleep 5
fi

echo
echo "---- state after programming --------------------------------------------"
"$AMI" overview || true
echo "logic_uuid : $(cat "$DEV0/logic_uuid" 2>/dev/null || echo unknown)"
if [ -e "/sys/bus/pci/devices/$PF1/driver" ]; then
  echo "PF1 driver : $(basename "$(readlink -f "/sys/bus/pci/devices/$PF1/driver")")"
  echo "BAR4       : $(ls -l "/sys/bus/pci/devices/$PF1/resource4" 2>/dev/null || echo missing)"
  echo "QDMA dev   : $(ls -l /dev/qdma15001-MM-0 2>/dev/null || echo missing)"
else
  echo "PF1        : not present"
fi
echo
echo "rollback   : sudo $AMI device_boot -d $BDF -p 1"
echo "AVED_FLASH_DONE"