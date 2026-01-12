#!/usr/bin/env bash
# Use set -e but allow some commands to fail (use || true where needed)
# Don't use -u (unset variables) or -o pipefail as they can cause issues
set -e

# Function to safely run commands that might fail
safe_run() {
  "$@" 2>&1 || {
    local exit_code=$?
    echo "[base] Command failed with exit code $exit_code: $*"
    return $exit_code
  }
}

echo "[base] =========================================="
echo "[base] Installing SeisComP in base image"
echo "[base] =========================================="
echo "[base] Working directory: $(pwd)"
echo "[base] Python3 path: $(command -v python3 || echo 'NOT FOUND')"
echo "[base] Python3 version: $(python3 --version 2>&1 || echo 'FAILED')"

GSM_INSTALL_DIR="/opt"
# GSM install_path from config (will be read later)
GSM_INSTALL_PATH="/opt/gsm"
# SeisComP should be installed directly at /opt/seiscomp
SEISCOMP_DIR="/opt/seiscomp"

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
  echo "[base] Python3 configured for GSM: $PYTHON3_CMD"
else
  echo "[base] ERROR: Python3 not found for GSM"
  exit 1
fi

# Install GSM
if [[ ! -d "$GSM_INSTALL_DIR/gsm" ]] || [[ ! -x "$GSM_INSTALL_DIR/gsm/gsm" ]]; then
  echo "[base] Downloading GSM from gempa.de..."
  cd /tmp
  wget -q https://data.gempa.de/gsm/gempa-gsm.tar.gz || {
    echo "[base] ERROR: Failed to download GSM package from gempa.de"
    exit 1
  }
  
  echo "[base] Extracting GSM package to /opt..."
  tar xvfz gempa-gsm.tar.gz -C /opt || {
    echo "[base] ERROR: Failed to extract GSM package"
    exit 1
  }
  
  if [[ -d "$GSM_INSTALL_DIR/gsm" ]] && [[ -x "$GSM_INSTALL_DIR/gsm/gsm" ]]; then
    echo "[base] GSM extracted to $GSM_INSTALL_DIR/gsm"
    chmod +x "$GSM_INSTALL_DIR/gsm/gsm" || true
  else
    echo "[base] ERROR: GSM directory structure not found after extraction"
    exit 1
  fi
  
  rm -f /tmp/gempa-gsm.tar.gz || true
fi

GSM_CMD="/opt/gsm/gsm"

# Patch GSM script for Python3 detection
if [[ -n "$PYTHON3_CMD" ]] && [[ -x "$PYTHON3_CMD" ]] && [[ -f "$GSM_CMD" ]]; then
  if [[ ! -f "$GSM_INSTALL_DIR/gsm/gsm.orig" ]]; then
    cp "$GSM_CMD" "$GSM_INSTALL_DIR/gsm/gsm.orig" || true
  fi
  
  if ! grep -q "# Patched by install-seiscomp.sh" "$GSM_CMD" 2>/dev/null; then
    echo "[base] Patching GSM script to fix Python3 detection..."
    
    # Patch 1: Add PYTHON3 export at the top
    if ! head -5 "$GSM_CMD" | grep -q "export PYTHON3=" 2>/dev/null; then
      GSM_CONTENT=$(tail -n +2 "$GSM_INSTALL_DIR/gsm/gsm.orig")
      {
        head -1 "$GSM_INSTALL_DIR/gsm/gsm.orig"
        echo "# Patched by install-seiscomp.sh"
        echo "export PYTHON3=\"$PYTHON3_CMD\""
        echo "export PYTHON=\"$PYTHON3_CMD\""
        echo "export PATH=\"/usr/bin:/usr/local/bin:\${PATH}\""
        echo "$GSM_CONTENT"
      } > "$GSM_CMD" || {
        echo "[base] ERROR: Failed to patch GSM script"
        exit 1
      }
    fi
    
    # Patch 2: Fix detect_python_bin() function
    if grep -q '>&2 echo "Searching Python executable"' "$GSM_CMD" 2>/dev/null; then
      awk '
        />&2 echo "Searching Python executable"/ {
          print
          print "\t# Patched by install-seiscomp.sh: use PYTHON3 env var if set"
          print "\tif [ -n \"${PYTHON3}\" ] && [ -x \"${PYTHON3}\" ]; then"
          print "\t\t>&2 echo \"Using PYTHON3 from environment: ${PYTHON3}\""
          print "\t\tpython_bin=\"${PYTHON3}\""
          print "\t\tminor_version=$(${python_bin} -c \"import sys; print(sys.version_info.minor)\") || error \"Could not detect Python minor version\""
          print "\t\ttest ${minor_version} -ge 9 && echo \"$python_bin\" && return 0"
          print "\tfi"
          next
        }
        { print }
      ' "$GSM_CMD" > "$GSM_CMD.tmp" && \
      mv "$GSM_CMD.tmp" "$GSM_CMD" || {
        echo "[base] WARNING: Failed to patch detect_python_bin function"
      }
    fi
    
    chmod +x "$GSM_CMD" || true
    echo "[base] GSM script patched successfully"
  fi
fi

# Copy GSM configuration
if [[ -f "/tmp/gsm.conf" ]] && [[ -d "$GSM_INSTALL_DIR/gsm" ]]; then
  echo "[base] Using provided GSM configuration file..."
  cp /tmp/gsm.conf "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
  # Read install_path from config
  if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
    GSM_INSTALL_PATH=$(grep "^install_path" "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "/opt/seiscomp")
    echo "[base] GSM install_path: $GSM_INSTALL_PATH"
    # SeisComP should be installed directly at install_path
    SEISCOMP_DIR="$GSM_INSTALL_PATH"
  fi
fi

# Run GSM setup commands in correct order:
# 1. gsm migrate (must run first)
# 2. gsm update (must run before install)
# 3. gsm install seiscomp (runs after migrate and update)

cd "$GSM_INSTALL_DIR/gsm"

# Step 1: Run gsm migrate (required before any other GSM operations)
echo "[base] Step 1: Running gsm migrate..."
"$GSM_CMD" migrate 2>&1 || {
  echo "[base] WARNING: gsm migrate failed, continuing anyway..."
}

# Step 2: Switch OS to ubuntu if needed (should be done before update)
echo "[base] Step 2: Checking OS compatibility..."
echo "[base] Current GSM config before OS switch:"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  grep -E "^os|^os_version" "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
fi

# Try different OS name formats and version formats
# GSM might expect different formats: "ubuntu", "debian", or version as "24.04" vs "24"
# Use || true to prevent script exit on failure
OS_SWITCHED=false
for os_name in ubuntu debian; do
  for os_ver in "24.04" "24" "22.04" "22" "20.04" "20"; do
    echo "[base] Attempting to switch GSM OS to $os_name $os_ver..."
    # Use || true to prevent script exit if command fails
    SWITCH_OUTPUT=$("$GSM_CMD" switch-os "$os_name" "$os_ver" -y 2>&1) || true
    SWITCH_EXIT=$?
    echo "$SWITCH_OUTPUT"
    if echo "$SWITCH_OUTPUT" | grep -q "switched\|already\|current"; then
      echo "[base] Successfully switched GSM OS to $os_name $os_ver"
      OS_SWITCHED=true
      break 2
    fi
    # Check if error indicates unsupported OS
    if echo "$SWITCH_OUTPUT" | grep -qi "not supported\|invalid\|unknown\|error"; then
      echo "[base] OS $os_name $os_ver not supported by GSM, trying next..."
      # Don't break, continue trying other versions
    fi
  done
done

if [[ "$OS_SWITCHED" == "false" ]]; then
  echo "[base] WARNING: OS switch failed for all attempted combinations"
  echo "[base] This might mean GSM doesn't support Ubuntu, or the config is already correct"
  echo "[base] Current GSM config after OS switch attempt:"
  if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
    echo "[base] Full GSM config:"
    cat "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
  fi
  echo "[base] Continuing with installation anyway - GSM might use auto-detection..."
fi

# Step 3: Update GSM package cache (required before install)
echo "[base] Step 3: Running gsm update (must complete before install)..."
UPDATE_OUTPUT=$(timeout 120 "$GSM_CMD" update 2>&1) || UPDATE_EXIT=$?
# Show relevant output, filter out SSL errors
echo "$UPDATE_OUTPUT" | grep -v "SSL\|HTTPSConnectionPool\|retries exceeded\|ERROR.*http request" || true
if echo "$UPDATE_OUTPUT" | grep -q "Nothing to do"; then
  echo "[base] GSM package cache is up to date"
fi
# Continue even if update had errors (SSL issues are common but non-fatal)
echo "[base] GSM update completed - ready to install SeisComP..."

# Verify GSM can list packages (this confirms GSM is working)
echo "[base] Verifying GSM is working by listing available packages..."
if "$GSM_CMD" list 2>&1 | head -20; then
  echo "[base] GSM is working correctly"
else
  echo "[base] WARNING: GSM list command had issues, but continuing with installation..."
fi

# Step 4: Install SeisComP (runs after migrate and update)
echo "[base] Step 4: Installing SeisComP via GSM (after migrate and update)..."
echo "[base] Final GSM config before installation:"
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  cat "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
else
  echo "[base] WARNING: GSM config file not found!"
fi

RELEASE_FOUND=false
for release in 7 8 9; do
  echo "[base] Trying SeisComP release $release..."
  if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
    sed -i "s/^release = .*/release = $release/" "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
    echo "[base] Updated GSM config to release $release"
  else
    echo "[base] WARNING: GSM config file not found at $GSM_INSTALL_DIR/gsm/gsm.conf"
  fi
  
  echo "[base] Running: $GSM_CMD install seiscomp -y"
  # Use || true to prevent script exit on failure, but capture exit code
  INSTALL_OUTPUT=$("$GSM_CMD" install seiscomp -y 2>&1) || INSTALL_EXIT=$?
  INSTALL_EXIT=${INSTALL_EXIT:-0}
  echo "[base] GSM install exit code: $INSTALL_EXIT"
  
  # Always show the full output for debugging
  echo "[base] Full GSM install output:"
  echo "$INSTALL_OUTPUT"
  echo "[base] --- End of GSM install output ---"
  
  # Check for success - GSM might return 0 even on failure, so check output and verify files
  if [[ $INSTALL_EXIT -eq 0 ]]; then
    # Check if there are any critical errors
    if echo "$INSTALL_OUTPUT" | grep -q "no longer supported\|Unable to locate package\|ERROR.*package\|not compatible\|not available"; then
      echo "[base] Installation failed for release $release (errors in output)"
      # Show the specific error
      echo "$INSTALL_OUTPUT" | grep -E "ERROR|WARNING|no longer supported|Unable to locate|not compatible|not available" || true
      continue
    fi
    
    # Check if installation actually succeeded by looking for success indicators
    if echo "$INSTALL_OUTPUT" | grep -qi "installed\|success\|complete\|package.*installed"; then
      echo "[base] GSM reported success for release $release"
      # Verify by checking if files were actually created
      sleep 2  # Give GSM time to complete file operations
      if [[ -d "$GSM_INSTALL_PATH" ]] || [[ -d "$GSM_INSTALL_PATH/seiscomp" ]] || [[ -d "/opt/seiscomp" ]]; then
        echo "[base] Installation verified - directory created"
        RELEASE_FOUND=true
        break
      else
        echo "[base] WARNING: GSM reported success but no directory found, trying next release..."
        echo "[base] Checked paths: $GSM_INSTALL_PATH, $GSM_INSTALL_PATH/seiscomp, /opt/seiscomp"
        ls -la /opt/ 2>&1 || true
      fi
    else
      echo "[base] No clear success indicator in output, checking if files exist..."
      # Even without success message, check if files were created
      sleep 2
      if [[ -d "$GSM_INSTALL_PATH" ]] || [[ -d "$GSM_INSTALL_PATH/seiscomp" ]] || [[ -d "/opt/seiscomp" ]]; then
        echo "[base] Installation directory found despite no success message"
        RELEASE_FOUND=true
        break
      else
        echo "[base] No installation directory found, trying next release..."
        echo "[base] Checked paths: $GSM_INSTALL_PATH, $GSM_INSTALL_PATH/seiscomp, /opt/seiscomp"
        ls -la /opt/ 2>&1 || true
      fi
    fi
  else
    echo "[base] GSM install command failed with exit code $INSTALL_EXIT"
    echo "$INSTALL_OUTPUT" | grep -E "ERROR|WARNING|no longer supported|Unable to locate|not compatible|not available" || echo "$INSTALL_OUTPUT" | tail -30
  fi
done

if [[ "$RELEASE_FOUND" == "false" ]]; then
  echo "[base] ERROR: Could not find a supported SeisComP release"
  echo "[base] Attempted releases: 7, 8, 9"
  echo "[base] Current OS configuration:"
  if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
    echo "[base] GSM config file contents:"
    cat "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
  else
    echo "[base] WARNING: GSM config file not found"
  fi
  echo "[base] Available directories in /opt:"
  ls -la /opt/ 2>&1 || true
  echo "[base] Please check GSM logs or try manual installation"
  echo "[base] You can try running: /opt/gsm/gsm list to see available packages"
  exit 1
fi

# Verify installation
echo "[base] Verifying SeisComP installation..."
echo "[base] Reading GSM configuration for install path..."
if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
  GSM_INSTALL_PATH=$(grep "^install_path" "$GSM_INSTALL_DIR/gsm/gsm.conf" | cut -d'=' -f2 | tr -d ' ' || echo "/opt/seiscomp")
  echo "[base] GSM install_path from config: $GSM_INSTALL_PATH"
else
  echo "[base] WARNING: GSM config not found, using default: /opt/seiscomp"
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

echo "[base] Checking for SeisComP installation in:"
for path in "${POSSIBLE_PATHS[@]}"; do
  echo "[base]   - $path"
done

SEISCOMP_FOUND=false
FOUND_PATH=""
for path in "${POSSIBLE_PATHS[@]}"; do
  if [[ -d "$path" ]]; then
    echo "[base] Found directory: $path"
    # Check for seiscomp binary
    if [[ -x "$path/bin/seiscomp" ]] || [[ -f "$path/bin/seiscomp" ]]; then
      echo "[base] ✓ SeisComP binary found: $path/bin/seiscomp"
      SEISCOMP_FOUND=true
      FOUND_PATH="$path"
      break
    else
      echo "[base]   Directory exists but no binary found, checking contents:"
      ls -la "$path" 2>&1 | head -10 || true
      # Check if there's a seiscomp subdirectory
      if [[ -d "$path/seiscomp" ]] && [[ -x "$path/seiscomp/bin/seiscomp" ]]; then
        echo "[base] ✓ Found SeisComP at: $path/seiscomp"
        SEISCOMP_FOUND=true
        FOUND_PATH="$path/seiscomp"
        break
      fi
    fi
  fi
done

# Also check what GSM actually created
echo "[base] Full /opt directory structure:"
ls -la /opt/ 2>&1 | head -20 || true
if [[ -d "/opt/seiscomp" ]]; then
  echo "[base] Contents of /opt/seiscomp:"
  ls -la /opt/seiscomp/ 2>&1 | head -20 || true
fi

if [[ "$SEISCOMP_FOUND" == "true" ]]; then
  echo "[base] =========================================="
  echo "[base] Base image SeisComP installation complete!"
  echo "[base] SeisComP location: $FOUND_PATH"
  echo "[base] =========================================="
  # If SeisComP was installed to /opt/seiscomp/seiscomp (GSM default), move it to /opt/seiscomp
  if [[ "$FOUND_PATH" == "/opt/seiscomp/seiscomp" ]] && [[ -d "/opt/seiscomp/seiscomp" ]]; then
    echo "[base] SeisComP found at /opt/seiscomp/seiscomp, moving to /opt/seiscomp..."
    # Move contents up one level
    if [[ -d "/opt/seiscomp/seiscomp/bin" ]]; then
      mv /opt/seiscomp/seiscomp/* /opt/seiscomp/ 2>/dev/null || true
      mv /opt/seiscomp/seiscomp/.[!.]* /opt/seiscomp/ 2>/dev/null || true
      rmdir /opt/seiscomp/seiscomp 2>/dev/null || true
      echo "[base] SeisComP moved to /opt/seiscomp"
      FOUND_PATH="/opt/seiscomp"
    fi
  fi
else
  echo "[base] ERROR: SeisComP directory not found after installation"
  echo "[base] Checked paths: ${POSSIBLE_PATHS[*]}"
  echo "[base] GSM install output (last 50 lines):"
  echo "$INSTALL_OUTPUT" | tail -50
  echo "[base] Checking GSM logs:"
  ls -la "$GSM_INSTALL_DIR/gsm/log/" 2>&1 | head -10 || echo "[base] No GSM logs found"
  exit 1
fi

