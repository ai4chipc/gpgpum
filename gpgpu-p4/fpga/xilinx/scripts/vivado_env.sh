#!/usr/bin/env bash
# =============================================================================
# vivado_env.sh -- locate the Vivado installation and set up the licence env.
#
# Usage:
#   source fpga/xilinx/scripts/vivado_env.sh [vivado_version]
#
# Exports:
#   VIVADO_VERSION        e.g. 2024.1
#   VIVADO_HOME           e.g. /opt/Xilinx/Vivado/2024.1
#   XILINXD_LICENSE_FILE  FlexNet server string
#
# Configure the local Vivado installation and its license server.
# =============================================================================

if [ -n "${1:-}" ]; then
  VIVADO_VERSION="$1"
else
  VIVADO_VERSION="2024.1"
fi

VIVADO_HOME="/opt/Xilinx/Vivado/$VIVADO_VERSION"
if [ ! -f "$VIVADO_HOME/settings64.sh" ]; then
  echo "ERROR: Vivado $VIVADO_VERSION not found under /opt/Xilinx/Vivado" >&2
  echo "available: $(ls -1 /opt/Xilinx/Vivado 2>/dev/null | tr '\n' ' ')" >&2
  if [ -n "${BASH_SOURCE:-}" ]; then return 1; else exit 1; fi
fi

# shellcheck disable=SC1090
. "$VIVADO_HOME/settings64.sh"

# Licence server: prefer the account's own FlexNet configuration, otherwise
# fall back to the local server on port 2100.
if [ -z "${XILINXD_LICENSE_FILE:-}" ]; then
  if [ -f "$HOME/.flexlmrc" ]; then
    XILINXD_LICENSE_FILE="$(sed -n 's/^XILINXD_LICENSE_FILE=//p' "$HOME/.flexlmrc" | head -1)"
  fi
fi
if [ -z "${XILINXD_LICENSE_FILE:-}" ]; then
  XILINXD_LICENSE_FILE="2100@$(hostname)"
fi

export VIVADO_VERSION VIVADO_HOME XILINXD_LICENSE_FILE
echo "vivado: $VIVADO_HOME (version $VIVADO_VERSION)"
