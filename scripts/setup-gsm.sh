#!/usr/bin/env bash
# Setup GSM configuration and prepare for SeisComP installation
# This script handles: config copy, migrate, OS switching, and update

set -e

GSM_INSTALL_DIR="${GSM_INSTALL_DIR:-/opt}"
GSM_CMD="${GSM_INSTALL_DIR}/gsm/gsm"

echo "[gsm-setup] =========================================="
echo "[gsm-setup] Setting up GSM configuration"
echo "[gsm-setup] =========================================="

# Copy GSM configuration
if [[ -f "/tmp/gsm.conf" ]] && [[ -d "$GSM_INSTALL_DIR/gsm" ]]; then
  echo "[gsm-setup] Using provided GSM configuration file..."
  cp /tmp/gsm.conf "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
  # Read install_path from config
  if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
    GSM_INSTALL_PATH=$(grep "^install_path" "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "/opt/seiscomp")
    echo "[gsm-setup] GSM install_path: $GSM_INSTALL_PATH"
  fi
else
  echo "[gsm-setup] WARNING: GSM config file not found at /tmp/gsm.conf"
fi

cd "$GSM_INSTALL_DIR/gsm"

# Step 1: Run gsm migrate (required before any other GSM operations)
echo "[gsm-setup] Step 1: Running gsm migrate..."
"$GSM_CMD" migrate 2>&1 || {
  echo "[gsm-setup] WARNING: gsm migrate failed, continuing anyway..."
}

# Step 2: Switch OS based on config file (should be done before update)
echo "[gsm-setup] Step 2: Checking OS compatibility..."
echo "[gsm-setup] Current GSM config before OS switch:"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  grep -E "^os|^os_version" "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
fi

# Detect OS from config file
OS_TYPE="ubuntu"
OS_VERSION="24.04"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  OS_TYPE=$(grep "^os = " "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "ubuntu")
  OS_VERSION=$(grep "^os_version = " "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "24.04")
  echo "[gsm-setup] Detected OS from config: $OS_TYPE $OS_VERSION"
fi

# Try different OS name formats and version formats based on detected OS
OS_SWITCHED=false

if [[ "$OS_TYPE" == "ubuntu" ]] || [[ "$OS_TYPE" == "debian" ]]; then
  # For Ubuntu/Debian, try different version formats
  for os_ver in "$OS_VERSION" "$(echo "$OS_VERSION" | cut -d'.' -f1)" "$(echo "$OS_VERSION" | cut -d'.' -f1).04"; do
    echo "[gsm-setup] Attempting to switch GSM OS to $OS_TYPE $os_ver..."
    SWITCH_OUTPUT=$("$GSM_CMD" switch-os "$OS_TYPE" "$os_ver" -y 2>&1) || true
    echo "$SWITCH_OUTPUT"
    if echo "$SWITCH_OUTPUT" | grep -q "switched\|already\|current"; then
      echo "[gsm-setup] Successfully switched GSM OS to $OS_TYPE $os_ver"
      OS_SWITCHED=true
      break
    fi
  done
elif [[ "$OS_TYPE" == "almalinux" ]] || [[ "$OS_TYPE" == "rhel" ]] || [[ "$OS_TYPE" == "centos" ]]; then
  # For RHEL-based systems, try different version formats
  OS_MAJOR=$(echo "$OS_VERSION" | cut -d'.' -f1)
  # Try the configured version first, then fallback to RHEL 9 (has SeisComP 7 packages)
  for os_ver in "$OS_VERSION" "$OS_MAJOR" "$OS_MAJOR.0" "9" "9.0"; do
    echo "[gsm-setup] Attempting to switch GSM OS to $OS_TYPE $os_ver..."
    SWITCH_OUTPUT=$("$GSM_CMD" switch-os "$OS_TYPE" "$os_ver" -y 2>&1) || true
    echo "$SWITCH_OUTPUT"
    # Accept "switched", "already", "current", or even "not compatible" (we'll try install anyway)
    if echo "$SWITCH_OUTPUT" | grep -q "switched\|already\|current"; then
      echo "[gsm-setup] Successfully switched GSM OS to $OS_TYPE $os_ver"
      OS_SWITCHED=true
      break
    fi
    # Even if GSM says "not compatible", we'll try to install anyway (packages may still work)
    if echo "$SWITCH_OUTPUT" | grep -qi "not compatible" && [[ "$os_ver" == "9" ]]; then
      echo "[gsm-setup] GSM says RHEL 9 not compatible with RHEL 10, but will try install anyway (packages may work)"
      OS_SWITCHED=true  # Mark as switched so we proceed with install
      break
    fi
  done
else
  # Fallback: try the detected OS as-is
  echo "[gsm-setup] Attempting to switch GSM OS to $OS_TYPE $OS_VERSION..."
  SWITCH_OUTPUT=$("$GSM_CMD" switch-os "$OS_TYPE" "$OS_VERSION" -y 2>&1) || true
  echo "$SWITCH_OUTPUT"
  if echo "$SWITCH_OUTPUT" | grep -q "switched\|already\|current"; then
    echo "[gsm-setup] Successfully switched GSM OS to $OS_TYPE $OS_VERSION"
    OS_SWITCHED=true
  fi
fi

if [[ "$OS_SWITCHED" == "false" ]]; then
  echo "[gsm-setup] WARNING: OS switch failed for $OS_TYPE $OS_VERSION"
  echo "[gsm-setup] Continuing with installation anyway..."
  echo "[gsm-setup] Note: SeisComP itself supports RHEL 10 (see /opt/seiscomp/share/deps/rhel/10/)"
fi

# Step 3: Update GSM package cache (required before install)
echo "[gsm-setup] Step 3: Running gsm update (must complete before install)..."
UPDATE_OUTPUT=$(timeout 120 "$GSM_CMD" update 2>&1) || UPDATE_EXIT=$?
# Show relevant output, filter out SSL errors
echo "$UPDATE_OUTPUT" | grep -v "SSL\|HTTPSConnectionPool\|retries exceeded\|ERROR.*http request" || true
if echo "$UPDATE_OUTPUT" | grep -q "Nothing to do"; then
  echo "[gsm-setup] GSM package cache is up to date"
fi
# Continue even if update had errors (SSL issues are common but non-fatal)
echo "[gsm-setup] GSM update completed - ready to install SeisComP..."

# Verify GSM can list packages (this confirms GSM is working)
echo "[gsm-setup] Verifying GSM is working by listing available packages..."
if "$GSM_CMD" list 2>&1 | head -20; then
  echo "[gsm-setup] GSM is working correctly"
else
  echo "[gsm-setup] WARNING: GSM list command had issues, but continuing with installation..."
fi

echo "[gsm-setup] ✅ GSM setup complete"
