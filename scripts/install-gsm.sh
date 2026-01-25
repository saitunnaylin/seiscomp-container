#!/usr/bin/env bash
# Install and patch GSM (Gempa Software Manager)
# This script handles GSM download, extraction, and Python3 patching

set -e

echo "[gsm] =========================================="
echo "[gsm] Installing GSM (Gempa Software Manager)"
echo "[gsm] =========================================="

GSM_INSTALL_DIR="${GSM_INSTALL_DIR:-/opt}"
GSM_CMD="${GSM_INSTALL_DIR}/gsm/gsm"

# Set Python3 environment variable for GSM
PYTHON3_CMD=""
if command -v python3 >/dev/null 2>&1; then
  PYTHON3_CMD=$(command -v python3)
elif [[ -x "/usr/bin/python3" ]]; then
  PYTHON3_CMD="/usr/bin/python3"
fi

if [[ -n "$PYTHON3_CMD" ]] && [[ -x "$PYTHON3_CMD" ]]; then
  export PYTHON3="$PYTHON3_CMD"
  export PYTHON="$PYTHON3_CMD"
  echo "[gsm] Python3 configured: $PYTHON3_CMD"
else
  echo "[gsm] ERROR: Python3 not found for GSM"
  exit 1
fi

# Install GSM
if [[ ! -d "$GSM_INSTALL_DIR/gsm" ]] || [[ ! -x "$GSM_CMD" ]]; then
  echo "[gsm] Downloading GSM from gempa.de..."
  cd /tmp
  wget -q https://data.gempa.de/gsm/gempa-gsm.tar.gz || {
    echo "[gsm] ERROR: Failed to download GSM package from gempa.de"
    exit 1
  }
  
  echo "[gsm] Extracting GSM package to $GSM_INSTALL_DIR..."
  tar xvfz gempa-gsm.tar.gz -C "$GSM_INSTALL_DIR" || {
    echo "[gsm] ERROR: Failed to extract GSM package"
    exit 1
  }
  
  if [[ -d "$GSM_INSTALL_DIR/gsm" ]] && [[ -x "$GSM_CMD" ]]; then
    echo "[gsm] GSM extracted to $GSM_INSTALL_DIR/gsm"
    chmod +x "$GSM_CMD" || true
  else
    echo "[gsm] ERROR: GSM directory structure not found after extraction"
    exit 1
  fi
  
  rm -f /tmp/gempa-gsm.tar.gz || true
else
  echo "[gsm] GSM already installed at $GSM_INSTALL_DIR/gsm"
fi

# Patch GSM script to ensure Python3 detection works in containers
# This is a known issue: GSM's Python3 detection can fail in containerized environments
if [[ -n "$PYTHON3_CMD" ]] && [[ -x "$PYTHON3_CMD" ]] && [[ -f "$GSM_CMD" ]]; then
  if ! grep -q "# Patched by install-gsm.sh" "$GSM_CMD" 2>/dev/null; then
    echo "[gsm] Patching GSM script to ensure Python3 detection..."
    
    # Backup original
    if [[ ! -f "$GSM_INSTALL_DIR/gsm/gsm.orig" ]]; then
      cp "$GSM_CMD" "$GSM_INSTALL_DIR/gsm/gsm.orig" || true
    fi
    
    # Simple patch: Add PYTHON3 export at the top
    if ! head -5 "$GSM_CMD" | grep -q "export PYTHON3=" 2>/dev/null; then
      GSM_CONTENT=$(tail -n +2 "$GSM_INSTALL_DIR/gsm/gsm.orig")
      {
        head -1 "$GSM_INSTALL_DIR/gsm/gsm.orig"
        echo "# Patched by install-gsm.sh - ensures PYTHON3 is set for container environments"
        echo "export PYTHON3=\"$PYTHON3_CMD\""
        echo "export PYTHON=\"$PYTHON3_CMD\""
        echo "export PATH=\"/usr/bin:/usr/local/bin:\${PATH}\""
        echo "$GSM_CONTENT"
      } > "$GSM_CMD" || {
        echo "[gsm] WARNING: Failed to patch GSM script, continuing anyway..."
        cp "$GSM_INSTALL_DIR/gsm/gsm.orig" "$GSM_CMD" || true
      }
    fi
    
    chmod +x "$GSM_CMD" || true
    echo "[gsm] GSM script patched (PYTHON3 export added)"
  else
    echo "[gsm] GSM script already patched"
  fi
fi

echo "[gsm] ✅ GSM installation complete"
