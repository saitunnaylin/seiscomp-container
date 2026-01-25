#!/usr/bin/env bash
# Verify SeisComP installation and fix directory structure if needed

set -e

GSM_INSTALL_DIR="${GSM_INSTALL_DIR:-/opt}"

echo "[verify] =========================================="
echo "[verify] Verifying SeisComP installation"
echo "[verify] =========================================="

# Read GSM configuration for install path
GSM_INSTALL_PATH="/opt/seiscomp"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  GSM_INSTALL_PATH=$(grep "^install_path" "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "/opt/seiscomp")
  echo "[verify] GSM install_path from config: $GSM_INSTALL_PATH"
else
  echo "[verify] WARNING: GSM config not found, using default: /opt/seiscomp"
  GSM_INSTALL_PATH="/opt/seiscomp"
fi

# Check multiple possible locations where SeisComP might be installed
# GSM typically installs to install_path/seiscomp, but we want it at install_path directly
POSSIBLE_PATHS=(
  "$GSM_INSTALL_PATH"            # Preferred: Direct at install_path (/opt/seiscomp)
  "$GSM_INSTALL_PATH/seiscomp"   # Fallback: install_path/seiscomp (GSM default)
  "/opt/seiscomp"                # Fallback
  "/opt/seiscomp/seiscomp"       # Fallback
)

echo "[verify] Checking for SeisComP installation in:"
for path in "${POSSIBLE_PATHS[@]}"; do
  echo "[verify]   - $path"
done

SEISCOMP_FOUND=false
FOUND_PATH=""
for path in "${POSSIBLE_PATHS[@]}"; do
  if [[ -d "$path" ]]; then
    echo "[verify] Found directory: $path"
    # Check for seiscomp binary
    if [[ -x "$path/bin/seiscomp" ]] || [[ -f "$path/bin/seiscomp" ]]; then
      echo "[verify] ✓ SeisComP binary found: $path/bin/seiscomp"
      SEISCOMP_FOUND=true
      FOUND_PATH="$path"
      break
    else
      echo "[verify]   Directory exists but no binary found, checking contents:"
      ls -la "$path" 2>&1 | head -10 || true
      # Check if there's a seiscomp subdirectory
      if [[ -d "$path/seiscomp" ]] && [[ -x "$path/seiscomp/bin/seiscomp" ]]; then
        echo "[verify] ✓ Found SeisComP at: $path/seiscomp"
        SEISCOMP_FOUND=true
        FOUND_PATH="$path/seiscomp"
        break
      fi
    fi
  fi
done

# Also check what GSM actually created
echo "[verify] Full /opt directory structure:"
ls -la /opt/ 2>&1 | head -20 || true
if [[ -d "/opt/seiscomp" ]]; then
  echo "[verify] Contents of /opt/seiscomp:"
  ls -la /opt/seiscomp/ 2>&1 | head -20 || true
fi

if [[ "$SEISCOMP_FOUND" == "true" ]]; then
  echo "[verify] =========================================="
  echo "[verify] Base image SeisComP installation complete!"
  echo "[verify] SeisComP location: $FOUND_PATH"
  echo "[verify] =========================================="
  # If SeisComP was installed to /opt/seiscomp/seiscomp (GSM default), move it to /opt/seiscomp
  if [[ "$FOUND_PATH" == "/opt/seiscomp/seiscomp" ]] && [[ -d "/opt/seiscomp/seiscomp" ]]; then
    echo "[verify] SeisComP found at /opt/seiscomp/seiscomp, moving to /opt/seiscomp..."
    # Move contents up one level
    if [[ -d "/opt/seiscomp/seiscomp/bin" ]]; then
      mv /opt/seiscomp/seiscomp/* /opt/seiscomp/ 2>/dev/null || true
      mv /opt/seiscomp/seiscomp/.[!.]* /opt/seiscomp/ 2>/dev/null || true
      rmdir /opt/seiscomp/seiscomp 2>/dev/null || true
      echo "[verify] SeisComP moved to /opt/seiscomp"
      FOUND_PATH="/opt/seiscomp"
    fi
  fi
  echo "[verify] ✅ Verification complete"
else
  echo "[verify] ERROR: SeisComP directory not found after installation"
  echo "[verify] Checked paths: ${POSSIBLE_PATHS[*]}"
  exit 1
fi
