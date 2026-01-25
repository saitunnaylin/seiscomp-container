#!/usr/bin/env bash
# Main orchestrator script for SeisComP installation on AlmaLinux/RHEL 10
# This script uses direct download instead of GSM (due to GSM metadata limitations)

set -e

echo "[base] =========================================="
echo "[base] Installing SeisComP in base image (AlmaLinux/RHEL 10)"
echo "[base] =========================================="
echo "[base] Working directory: $(pwd)"
echo "[base] Python3 path: $(command -v python3 || echo 'NOT FOUND')"
echo "[base] Python3 version: $(python3 --version 2>&1 || echo 'FAILED')"

# Set environment variables
export SEISCOMP_DIR="/opt/seiscomp"
export SEISCOMP_RELEASE="7"

# Script directory - when running in container, scripts are in /usr/local/bin/scripts
SCRIPTS_DIR="/usr/local/bin/scripts"
if [[ ! -d "$SCRIPTS_DIR" ]] && [[ -d "$(dirname "${BASH_SOURCE[0]}")/scripts" ]]; then
  SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/scripts" && pwd)"
fi

if [[ ! -d "$SCRIPTS_DIR" ]]; then
  echo "[base] ERROR: Scripts directory not found. Expected: /usr/local/bin/scripts or ./scripts"
  exit 1
fi

# For AlmaLinux/RHEL 10, use direct download (bypass GSM due to metadata limitations)
echo "[base] Using direct download method for AlmaLinux/RHEL 10 (GSM metadata limitation workaround)"
echo "[base] Downloading SeisComP directly from Gempa repository..."

if [[ -f "$SCRIPTS_DIR/install-seiscomp-direct.sh" ]]; then
  bash "$SCRIPTS_DIR/install-seiscomp-direct.sh"
else
  echo "[base] ERROR: install-seiscomp-direct.sh not found at $SCRIPTS_DIR/install-seiscomp-direct.sh"
  exit 1
fi

echo "[base] =========================================="
echo "[base] ✅ SeisComP installation complete!"
echo "[base] =========================================="
