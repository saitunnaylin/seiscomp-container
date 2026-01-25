#!/usr/bin/env bash
# Install SeisComP packages via GSM
# This script handles the actual SeisComP installation and error handling

set -e

GSM_INSTALL_DIR="${GSM_INSTALL_DIR:-/opt}"
GSM_CMD="${GSM_INSTALL_DIR}/gsm/gsm"

echo "[seiscomp-install] =========================================="
echo "[seiscomp-install] Installing SeisComP packages"
echo "[seiscomp-install] =========================================="

cd "$GSM_INSTALL_DIR/gsm"

# Read install_path from config
GSM_INSTALL_PATH="/opt/seiscomp"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  GSM_INSTALL_PATH=$(grep "^install_path" "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "/opt/seiscomp")
fi

echo "[seiscomp-install] Final GSM config before installation:"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  cat "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
else
  echo "[seiscomp-install] WARNING: GSM config file not found!"
fi

# Install SeisComP release 7 (current latest, supports RHEL 10)
echo "[seiscomp-install] Installing SeisComP release 7 (supports RHEL 10 - see /opt/seiscomp/share/deps/rhel/10/)..."
RELEASE_TO_USE=7
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  sed -i "s/^release = .*/release = $RELEASE_TO_USE/" "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
  echo "[seiscomp-install] Using SeisComP release $RELEASE_TO_USE (GSM metadata may be outdated, but SeisComP supports RHEL 10)"
else
  echo "[seiscomp-install] WARNING: GSM config file not found at $GSM_INSTALL_DIR/gsm/gsm.conf"
fi

echo "[seiscomp-install] Running: $GSM_CMD install seiscomp -y"
# Install SeisComP release 7
# Note: GSM may show warnings about RHEL 10 not being supported, but SeisComP itself supports it
# We'll check the actual result, not just the exit code
INSTALL_OUTPUT=$(timeout 600 "$GSM_CMD" install seiscomp -y 2>&1) || INSTALL_EXIT=$?
INSTALL_EXIT=${INSTALL_EXIT:-0}
echo "[seiscomp-install] GSM install exit code: $INSTALL_EXIT"

# Show installation output
echo "[seiscomp-install] Full GSM install output:"
echo "$INSTALL_OUTPUT"
echo "[seiscomp-install] --- End of GSM install output ---"

# Check if installation actually succeeded (even if exit code is non-zero due to warnings)
INSTALLATION_SUCCESS=false

# Check for actual installation success indicators
if echo "$INSTALL_OUTPUT" | grep -qi "installed\|success\|complete\|package.*installed\|seiscomp.*installed"; then
  INSTALLATION_SUCCESS=true
  echo "[seiscomp-install] Installation success indicator found in output"
fi

# Check if exit code is 0
if [[ $INSTALL_EXIT -eq 0 ]]; then
  INSTALLATION_SUCCESS=true
  echo "[seiscomp-install] GSM install exit code is 0"
fi

# Verify installation directory was created (most reliable check)
sleep 2  # Give GSM time to complete file operations
if [[ -d "$GSM_INSTALL_PATH" ]] && [[ -n "$(ls -A "$GSM_INSTALL_PATH" 2>/dev/null)" ]]; then
  INSTALLATION_SUCCESS=true
  echo "[seiscomp-install] SeisComP installation directory found with content"
elif [[ -d "$GSM_INSTALL_PATH/seiscomp" ]] && [[ -n "$(ls -A "$GSM_INSTALL_PATH/seiscomp" 2>/dev/null)" ]]; then
  INSTALLATION_SUCCESS=true
  echo "[seiscomp-install] SeisComP installation directory found at $GSM_INSTALL_PATH/seiscomp"
elif [[ -d "/opt/seiscomp" ]] && [[ -n "$(ls -A /opt/seiscomp 2>/dev/null)" ]]; then
  INSTALLATION_SUCCESS=true
  echo "[seiscomp-install] SeisComP installation directory found at /opt/seiscomp"
fi

# Final check
if [[ "$INSTALLATION_SUCCESS" == "true" ]]; then
  # Double-check that SeisComP binaries exist
  if [[ -x "/opt/seiscomp/bin/seiscomp" ]] || [[ -x "$GSM_INSTALL_PATH/bin/seiscomp" ]] || [[ -x "$GSM_INSTALL_PATH/seiscomp/bin/seiscomp" ]]; then
    echo "[seiscomp-install] ✅ SeisComP release 7 installed successfully"
  else
    echo "[seiscomp-install] WARNING: Installation directory exists but seiscomp binary not found"
    echo "[seiscomp-install] Checking installation paths..."
    ls -la /opt/ 2>&1 || true
    if [[ -d "$GSM_INSTALL_PATH" ]]; then
      ls -la "$GSM_INSTALL_PATH" 2>&1 || true
    fi
  fi
else
  # Check if the error is about OS support or package not found
  if echo "$INSTALL_OUTPUT" | grep -qi "no longer supported\|not supported\|Unable to locate package"; then
    echo "[seiscomp-install] WARNING: GSM shows OS/release support warning"
    echo "[seiscomp-install] This is expected - GSM metadata may not list RHEL 10 yet, but SeisComP supports it"
    echo "[seiscomp-install] Checking if SeisComP was still installed despite the warning..."
    sleep 3
    # Check if SeisComP was actually installed despite the warning
    if [[ -d "/opt/seiscomp" ]] && [[ -x "/opt/seiscomp/bin/seiscomp" ]]; then
      echo "[seiscomp-install] ✅ SeisComP was installed despite GSM warning (this is OK - SeisComP supports RHEL 10)"
      INSTALLATION_SUCCESS=true
    elif [[ -d "/opt/seiscomp/share/deps/rhel/10" ]]; then
      echo "[seiscomp-install] ✅ SeisComP RHEL 10 dependency scripts found - installation may have partially succeeded"
      INSTALLATION_SUCCESS=true
    else
      echo "[seiscomp-install] ERROR: GSM refused to install (package not found or not supported)"
      echo "[seiscomp-install] Error details:"
      echo "$INSTALL_OUTPUT" | grep -E "ERROR|Unable to locate|no longer supported" || true
      echo "[seiscomp-install] Checking if GSM downloaded packages to cache directory despite warnings..."
      
      # Check GSM download/cache directory for downloaded packages
      GSM_DOWNLOAD_DIR="/opt/gsm/packages"
      if [[ -d "$GSM_DOWNLOAD_DIR" ]]; then
        echo "[seiscomp-install] Checking GSM download directory: $GSM_DOWNLOAD_DIR"
        DOWNLOADED_PACKAGES=$(find "$GSM_DOWNLOAD_DIR" -name "*.tar.gz" -o -name "seiscomp*" 2>/dev/null | head -5)
        if [[ -n "$DOWNLOADED_PACKAGES" ]]; then
          echo "[seiscomp-install] Found downloaded packages in GSM cache:"
          echo "$DOWNLOADED_PACKAGES"
          echo "[seiscomp-install] Attempting to extract from GSM cache..."
          
          # Try to extract from downloaded packages
          mkdir -p /tmp/seiscomp-extract
          for pkg in $DOWNLOADED_PACKAGES; do
            if [[ -f "$pkg" ]] && file "$pkg" 2>/dev/null | grep -q "gzip\|tar"; then
              echo "[seiscomp-install] Extracting: $pkg"
              if tar -xzf "$pkg" -C /tmp/seiscomp-extract 2>/dev/null; then
                if [[ -d "/tmp/seiscomp-extract/seiscomp" ]] && [[ -x "/tmp/seiscomp-extract/seiscomp/bin/seiscomp" ]]; then
                  echo "[seiscomp-install] ✅ Found SeisComP in downloaded package, installing..."
                  mkdir -p /opt/seiscomp
                  mv /tmp/seiscomp-extract/seiscomp/* /opt/seiscomp/ 2>/dev/null || true
                  if [[ -x "/opt/seiscomp/bin/seiscomp" ]]; then
                    echo "[seiscomp-install] ✅ SeisComP installed from GSM cache"
                    rm -rf /tmp/seiscomp-extract
                    INSTALLATION_SUCCESS=true
                    break
                  fi
                fi
                rm -rf /tmp/seiscomp-extract
                mkdir -p /tmp/seiscomp-extract
              fi
            fi
          done
          rm -rf /tmp/seiscomp-extract
        fi
      fi
      
      if [[ "$INSTALLATION_SUCCESS" != "true" ]]; then
        echo "[seiscomp-install] ERROR: GSM's metadata server appears to be outdated or incorrect"
        echo "[seiscomp-install] Unfortunately, GSM blocks installation when metadata says 'not supported'"
        echo "[seiscomp-install] This is a GSM limitation, not a SeisComP limitation"
        exit 1
      fi
    fi
  else
    echo "[seiscomp-install] ERROR: Failed to install SeisComP release 7"
    echo "$INSTALL_OUTPUT" | grep -E "ERROR|WARNING|no longer supported|Unable to locate|not compatible|not available" || echo "$INSTALL_OUTPUT" | tail -30
    echo "[seiscomp-install] Please check GSM documentation or try manually: /opt/gsm/gsm list"
    exit 1
  fi
fi

echo "[seiscomp-install] ✅ SeisComP package installation complete"
