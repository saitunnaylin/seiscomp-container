#!/usr/bin/env bash
# Main orchestrator script for SeisComP installation
# This script coordinates the installation process by calling focused scripts

set -e

echo "[base] =========================================="
echo "[base] Installing SeisComP in base image"
echo "[base] =========================================="
echo "[base] Working directory: $(pwd)"
echo "[base] Python3 path: $(command -v python3 || echo 'NOT FOUND')"
echo "[base] Python3 version: $(python3 --version 2>&1 || echo 'FAILED')"

# Set environment variables for sub-scripts
export GSM_INSTALL_DIR="/opt"
export SEISCOMP_DIR="/opt/seiscomp"

# Script directory - when running in container, scripts are in /usr/local/bin/scripts
# When running locally (for testing), scripts are relative to this file
SCRIPTS_DIR="/usr/local/bin/scripts"
if [[ ! -d "$SCRIPTS_DIR" ]] && [[ -d "$(dirname "${BASH_SOURCE[0]}")/scripts" ]]; then
  SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/scripts" && pwd)"
fi

if [[ ! -d "$SCRIPTS_DIR" ]]; then
  echo "[base] ERROR: Scripts directory not found. Expected: /usr/local/bin/scripts or ./scripts"
  exit 1
fi

# Step 1: Install and patch GSM
echo "[base] Step 1: Installing GSM..."
if [[ -f "$SCRIPTS_DIR/install-gsm.sh" ]]; then
  bash "$SCRIPTS_DIR/install-gsm.sh"
else
  echo "[base] ERROR: install-gsm.sh not found at $SCRIPTS_DIR/install-gsm.sh"
  exit 1
fi

# Step 2: Setup GSM (config, migrate, OS switch, update)
echo "[base] Step 2: Setting up GSM..."
if [[ -f "$SCRIPTS_DIR/setup-gsm.sh" ]]; then
  bash "$SCRIPTS_DIR/setup-gsm.sh"
else
  echo "[base] ERROR: setup-gsm.sh not found at $SCRIPTS_DIR/setup-gsm.sh"
  exit 1
fi

# Step 3: Install SeisComP packages
echo "[base] Step 3: Installing SeisComP packages..."
if [[ -f "$SCRIPTS_DIR/install-seiscomp-packages.sh" ]]; then
  bash "$SCRIPTS_DIR/install-seiscomp-packages.sh"
else
  echo "[base] ERROR: install-seiscomp-packages.sh not found at $SCRIPTS_DIR/install-seiscomp-packages.sh"
  exit 1
fi

# Step 4: Verify installation
echo "[base] Step 4: Verifying SeisComP installation..."
if [[ -f "$SCRIPTS_DIR/verify-seiscomp.sh" ]]; then
  bash "$SCRIPTS_DIR/verify-seiscomp.sh"
else
  echo "[base] ERROR: verify-seiscomp.sh not found at $SCRIPTS_DIR/verify-seiscomp.sh"
  exit 1
fi

echo "[base] =========================================="
echo "[base] ✅ SeisComP installation complete!"
echo "[base] =========================================="
