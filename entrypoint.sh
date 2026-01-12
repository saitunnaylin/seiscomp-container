#!/usr/bin/env bash
set -euo pipefail

echo "[sc7] starting container on Ubuntu 24.04"
echo "[sc7] DB: ${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}"
echo "[sc7] DB Users: Read=${SC7_DB_USER_READ:-seiscomp_ro}, Write=${SC7_DB_USER_WRITE:-seiscomp_rw}"

SEISCOMP_DIR="/opt/seiscomp"
SEISCOMP_CONFIG_DIR="/opt/seiscomp/etc"
SEISCOMP_DATA_DIR="/opt/seiscomp/data"
PKG_DIR="/opt/seiscomp/packages"
GSM_DIR="/opt/gsm"
GSM_BIN="/opt/gsm/gsm"

# Configuration overwrite behavior
# Set SC7_OVERWRITE_CONFIG=true to force regeneration of config files
# Default: false (preserves manual edits)
SC7_OVERWRITE_CONFIG="${SC7_OVERWRITE_CONFIG:-false}"

# Ensure sysop user exists (as per Gempa documentation)
if ! id -u sysop >/dev/null 2>&1; then
  echo "[sc7] Creating sysop user..."
  # Create sysop user with explicit UID 1000 and ensure home directory is created
  useradd -m -s /bin/bash -u 1000 sysop 2>&1 || {
    echo "[sc7] WARNING: useradd failed, trying alternative method..."
    # If useradd fails (e.g., UID 1000 already in use), try without UID
    useradd -m -s /bin/bash sysop 2>&1 || {
      echo "[sc7] ERROR: Failed to create sysop user"
      exit 1
    }
  }
  echo "[sc7] sysop user created successfully"
else
  echo "[sc7] sysop user already exists"
fi

# Verify sysop user exists and has proper setup
if ! id -u sysop >/dev/null 2>&1; then
  echo "[sc7] ERROR: sysop user does not exist after creation attempt"
  exit 1
fi

# Ensure sysop user has a home directory
if [[ ! -d /home/sysop ]]; then
  echo "[sc7] Creating home directory for sysop user..."
  mkdir -p /home/sysop
  chown sysop:sysop /home/sysop
fi

# Configure passwordless sudo for sysop user (required for install-deps)
if ! grep -q "^sysop.*NOPASSWD" /etc/sudoers 2>/dev/null; then
  echo "[sc7] Configuring passwordless sudo for sysop user..."
  # Install sudo if not already installed
  if ! command -v sudo >/dev/null 2>&1; then
    apt-get update && apt-get install -y sudo && rm -rf /var/lib/apt/lists/*
  fi
  echo "sysop ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers || {
    echo "[sc7] WARNING: Failed to configure sudo, install-deps may fail"
  }
fi

# Ensure sysop user owns SeisComP directories
echo "[sc7] Setting ownership of SeisComP directories to sysop user..."
chown -R sysop:sysop /opt/seiscomp /opt/gsm 2>/dev/null || true

# Wait for PostgreSQL to be ready
wait_for_db() {
  echo "[sc7] Waiting for PostgreSQL database to be ready..."
  SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
  SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
  
  # Check if psql is available
  if ! command -v psql >/dev/null 2>&1; then
    echo "[sc7] ERROR: psql command not found. Installing postgresql-client..."
    apt-get update -qq && apt-get install -y -qq postgresql-client >/dev/null 2>&1 || {
      echo "[sc7] ERROR: Failed to install postgresql-client"
      exit 1
    }
  fi
  
  # Display connection parameters for debugging (without passwords)
  echo "[sc7] Database connection parameters:"
  echo "[sc7]   Host: ${SC7_DB_HOST}"
  echo "[sc7]   Port: ${SC7_DB_PORT}"
  echo "[sc7]   Database: ${SC7_DB_NAME}"
  echo "[sc7]   Admin User: ${POSTGRES_USER:-seiscomp}"
  
  # First, wait for database to accept connections (using admin user)
  echo "[sc7] Checking if database is accepting connections..."
  MAX_RETRIES=60
  RETRY_COUNT=0
  while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    # Capture both output and exit code
    DB_OUTPUT=$(PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c '\q' 2>&1) && DB_SUCCESS=0 || DB_SUCCESS=1
    
    if [ $DB_SUCCESS -eq 0 ]; then
      echo "[sc7] Database is accepting connections"
      break
    else
      RETRY_COUNT=$((RETRY_COUNT + 1))
      if [ $RETRY_COUNT -eq 1 ] || [ $((RETRY_COUNT % 5)) -eq 0 ]; then
        # Show error message on first attempt and every 5th attempt
        echo "[sc7] Database is unavailable (attempt $RETRY_COUNT/$MAX_RETRIES) - error:"
        echo "$DB_OUTPUT" | head -5 | sed 's/^/[sc7]   /'
      else
        echo "[sc7] Database is unavailable - sleeping (attempt $RETRY_COUNT/$MAX_RETRIES)"
      fi
      sleep 2
    fi
  done
  
  if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
    echo "[sc7] ERROR: Failed to connect to database after $MAX_RETRIES attempts"
    echo "[sc7] Connection details:"
    echo "[sc7]   Host: ${SC7_DB_HOST}"
    echo "[sc7]   Port: ${SC7_DB_PORT}"
    echo "[sc7]   Database: ${SC7_DB_NAME}"
    echo "[sc7]   User: ${POSTGRES_USER:-seiscomp}"
    echo "[sc7] Testing network connectivity..."
    if command -v nc >/dev/null 2>&1; then
      nc -zv "${SC7_DB_HOST}" "${SC7_DB_PORT}" 2>&1 || echo "[sc7] Network connection to ${SC7_DB_HOST}:${SC7_DB_PORT} failed"
    elif command -v timeout >/dev/null 2>&1; then
      timeout 2 bash -c "echo > /dev/tcp/${SC7_DB_HOST}/${SC7_DB_PORT}" 2>&1 || echo "[sc7] Network connection to ${SC7_DB_HOST}:${SC7_DB_PORT} failed"
    else
      echo "[sc7] Cannot test network connectivity (nc and timeout not available)"
    fi
    exit 1
  fi
  
  # Check if read/write users exist, if not create them
  echo "[sc7] Checking if database users exist..."
  USER_EXISTS=$(PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -tAc "SELECT 1 FROM pg_roles WHERE rolname='${SC7_DB_USER_WRITE}'" 2>&1 | grep -v "ERROR" | head -1 || echo "0")
  
  if [[ "$USER_EXISTS" != "1" ]]; then
    echo "[sc7] Database users do not exist, creating them..."
    # Create read-only user
    if PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "CREATE USER ${SC7_DB_USER_READ:-seiscomp_ro} WITH PASSWORD '${SC7_DB_PASS_READ:-seiscomp_ro}';" 2>&1; then
      echo "[sc7] Created read-only user: ${SC7_DB_USER_READ:-seiscomp_ro}"
    else
      echo "[sc7] WARNING: Failed to create read-only user (may already exist)"
    fi
    PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "GRANT CONNECT ON DATABASE ${SC7_DB_NAME} TO ${SC7_DB_USER_READ:-seiscomp_ro}; GRANT USAGE ON SCHEMA public TO ${SC7_DB_USER_READ:-seiscomp_ro};" 2>&1 | grep -v "ERROR" || true
    
    # Create write user
    if PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "CREATE USER ${SC7_DB_USER_WRITE} WITH PASSWORD '${SC7_DB_PASS_WRITE}';" 2>&1; then
      echo "[sc7] Created write user: ${SC7_DB_USER_WRITE}"
    else
      echo "[sc7] WARNING: Failed to create write user (may already exist)"
    fi
    PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "GRANT ALL PRIVILEGES ON DATABASE ${SC7_DB_NAME} TO ${SC7_DB_USER_WRITE}; GRANT ALL PRIVILEGES ON SCHEMA public TO ${SC7_DB_USER_WRITE};" 2>&1 | grep -v "ERROR" || true
    echo "[sc7] Database users configured"
  else
    echo "[sc7] Database users already exist"
  fi
  
  # Now verify we can connect with write user
  echo "[sc7] Verifying connection with write user..."
  RETRY_COUNT=0
  while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    # Capture both output and exit code
    DB_OUTPUT=$(PGPASSWORD="${SC7_DB_PASS_WRITE}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${SC7_DB_USER_WRITE}" -d "${SC7_DB_NAME}" -c '\q' 2>&1) && DB_SUCCESS=0 || DB_SUCCESS=1
    
    if [ $DB_SUCCESS -eq 0 ]; then
      echo "[sc7] Successfully connected with write user"
      break
    else
      RETRY_COUNT=$((RETRY_COUNT + 1))
      if [ $RETRY_COUNT -eq 1 ] || [ $((RETRY_COUNT % 5)) -eq 0 ]; then
        echo "[sc7] Cannot connect with write user (attempt $RETRY_COUNT/$MAX_RETRIES) - error:"
        echo "$DB_OUTPUT" | head -5 | sed 's/^/[sc7]   /'
      else
        echo "[sc7] Cannot connect with write user - sleeping (attempt $RETRY_COUNT/$MAX_RETRIES)"
      fi
      sleep 2
    fi
  done
  
  if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
    echo "[sc7] ERROR: Failed to connect with write user after $MAX_RETRIES attempts"
    exit 1
  fi
  
  echo "[sc7] Database is ready!"
}

# Check if SeisComP is already installed (from base image)
if [[ -d "$SEISCOMP_DIR" ]] && [[ -x "$SEISCOMP_DIR/bin/seiscomp" ]]; then
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  echo "[sc7] Found SeisComP installation at $SEISCOMP_DIR (from base image)"
  echo "[sc7] Skipping SeisComP installation, using pre-installed version"
else
  echo "[sc7] WARNING: SeisComP not found in base image, attempting installation..."
  # Install SeisComP using GSM
  if [[ "${USE_GSM:-0}" == "1" ]]; then
    # Set Python3 environment variable EARLY for GSM (required for venv creation)
    # Reference: https://github.com/FMassin/scpbd and https://github.com/IPGP/seiscomp-gui-docker
    PYTHON3_CMD=""
    if command -v python3 >/dev/null 2>&1; then
      PYTHON3_CMD=$(command -v python3)
    elif [[ -x "/usr/bin/python3" ]]; then
      PYTHON3_CMD="/usr/bin/python3"
    fi
    
    if [[ -n "$PYTHON3_CMD" ]] && [[ -x "$PYTHON3_CMD" ]]; then
      export PYTHON3="$PYTHON3_CMD"
      export PYTHON="$PYTHON3_CMD"
      echo "[sc7] Python3 configured for GSM (early): $PYTHON3_CMD"
      # Verify Python3 works
      "$PYTHON3_CMD" --version || {
        echo "[sc7] WARNING: Python3 found but version check failed"
      }
      # Verify venv module is available
      "$PYTHON3_CMD" -m venv --help >/dev/null 2>&1 || {
        echo "[sc7] WARNING: venv module may not be available"
      }
    else
      echo "[sc7] ERROR: Python3 not found for GSM"
      exit 1
    fi
    
    # Install GSM following gempa.de instructions: https://www.gempa.de/news/2021/07/gsm/
    # Extract GSM to /opt/gsm
    GSM_INSTALL_DIR="/opt"
    mkdir -p "$GSM_INSTALL_DIR"
    
    # Check if GSM is already installed at /opt/gsm, otherwise download from gempa.de
    # Following official GSM installation steps from https://www.gempa.de/news/2021/07/gsm/
    if [[ -d "$GSM_INSTALL_DIR/gsm" ]] && [[ -x "$GSM_INSTALL_DIR/gsm/gsm" ]]; then
      echo "[sc7] Found existing GSM installation at $GSM_INSTALL_DIR/gsm"
    else
      # Step 1: Download GSM from gempa.de (as per documentation)
      # Documentation shows: cd $HOME/install && wget https://data.gempa.de/gsm/gempa-gsm.tar.gz
      echo "[sc7] Downloading GSM from gempa.de..."
      cd /tmp
      wget -q https://data.gempa.de/gsm/gempa-gsm.tar.gz || {
        echo "[sc7] ERROR: Failed to download GSM package from gempa.de"
        exit 1
      }
      
      # Step 2: Extract the package (as per documentation)
      # The tar file contains a 'gsm' directory, so extract to /opt to get /opt/gsm/
      # Documentation shows: tar xvfz gempa-gsm.tar.gz
      echo "[sc7] Extracting GSM package to /opt..."
      tar xvfz gempa-gsm.tar.gz -C /opt || {
        echo "[sc7] ERROR: Failed to extract GSM package"
        exit 1
      }
      
      # Verify the extraction created /opt/gsm/ with the gsm executable
      if [[ -d "$GSM_INSTALL_DIR/gsm" ]] && [[ -x "$GSM_INSTALL_DIR/gsm/gsm" ]]; then
        echo "[sc7] GSM extracted to $GSM_INSTALL_DIR/gsm"
        chmod +x "$GSM_INSTALL_DIR/gsm/gsm" || true
        
        # Patch the GSM script directly to fix Python3 detection
        # The detect_python_bin() function uses 'which python3' which fails
        # We need to patch it to use PYTHON3 env var if set, or ensure PATH includes /usr/bin
        # Reference: https://github.com/FMassin/scpbd
        if [[ -n "$PYTHON3_CMD" ]] && [[ -x "$PYTHON3_CMD" ]] && [[ -f "$GSM_INSTALL_DIR/gsm/gsm" ]]; then
          # Backup original GSM script
          if [[ ! -f "$GSM_INSTALL_DIR/gsm/gsm.orig" ]]; then
            cp "$GSM_INSTALL_DIR/gsm/gsm" "$GSM_INSTALL_DIR/gsm/gsm.orig" || true
          fi
          
          # Check if already patched
          if ! grep -q "# Patched by entrypoint.sh" "$GSM_INSTALL_DIR/gsm/gsm" 2>/dev/null; then
            echo "[sc7] Patching GSM script to fix Python3 detection..."
            
            # Patch 1: Add PYTHON3 export at the top if not present
            if ! head -5 "$GSM_INSTALL_DIR/gsm/gsm" | grep -q "export PYTHON3=" 2>/dev/null; then
              GSM_CONTENT=$(tail -n +2 "$GSM_INSTALL_DIR/gsm/gsm.orig")
              {
                head -1 "$GSM_INSTALL_DIR/gsm/gsm.orig"
                echo "# Patched by entrypoint.sh"
                echo "export PYTHON3=\"$PYTHON3_CMD\""
                echo "export PYTHON=\"$PYTHON3_CMD\""
                echo "export PATH=\"/usr/bin:/usr/local/bin:\${PATH}\""
                echo "$GSM_CONTENT"
              } > "$GSM_INSTALL_DIR/gsm/gsm" || {
                echo "[sc7] ERROR: Failed to patch GSM script, restoring original..."
                cp "$GSM_INSTALL_DIR/gsm/gsm.orig" "$GSM_INSTALL_DIR/gsm/gsm" || true
              }
            fi
            
            # Patch 2: Fix detect_python_bin() function to use PYTHON3 env var
            # Insert check for PYTHON3 right after "Searching Python executable" line
            if grep -q '>&2 echo "Searching Python executable"' "$GSM_INSTALL_DIR/gsm/gsm" 2>/dev/null; then
              # Use awk to insert the patch after the "Searching Python executable" line
              awk '
                />&2 echo "Searching Python executable"/ {
                  print
                  print "\t# Patched by entrypoint.sh: use PYTHON3 env var if set"
                  print "\tif [ -n \"${PYTHON3}\" ] && [ -x \"${PYTHON3}\" ]; then"
                  print "\t\t>&2 echo \"Using PYTHON3 from environment: ${PYTHON3}\""
                  print "\t\tpython_bin=\"${PYTHON3}\""
                  print "\t\tminor_version=$(${python_bin} -c \"import sys; print(sys.version_info.minor)\") || error \"Could not detect Python minor version\""
                  print "\t\ttest ${minor_version} -ge 9 && echo \"$python_bin\" && return 0"
                  print "\tfi"
                  next
                }
                { print }
              ' "$GSM_INSTALL_DIR/gsm/gsm" > "$GSM_INSTALL_DIR/gsm/gsm.tmp" && \
              mv "$GSM_INSTALL_DIR/gsm/gsm.tmp" "$GSM_INSTALL_DIR/gsm/gsm" || {
                echo "[sc7] WARNING: Failed to patch detect_python_bin function with awk, trying sed..."
                # Fallback: simpler sed approach - insert after the echo line
                sed -i '/>&2 echo "Searching Python executable"/a\\t# Patched by entrypoint.sh\n\tif [ -n "${PYTHON3}" ] \&\& [ -x "${PYTHON3}" ]; then\n\t\t>&2 echo "Using PYTHON3: ${PYTHON3}"\n\t\tpython_bin="${PYTHON3}"\n\t\tminor_version=$(${python_bin} -c "import sys; print(sys.version_info.minor)") || error "Could not detect Python minor version"\n\t\ttest ${minor_version} -ge 9 \&\& echo "$python_bin" \&\& return 0\n\tfi' "$GSM_INSTALL_DIR/gsm/gsm" || {
                  echo "[sc7] WARNING: Failed to patch detect_python_bin function"
                }
              }
            fi
            
            chmod +x "$GSM_INSTALL_DIR/gsm/gsm" || true
            echo "[sc7] GSM script patched successfully"
          else
            echo "[sc7] GSM script already patched"
          fi
        fi
      else
        echo "[sc7] ERROR: GSM directory structure not found after extraction"
        echo "[sc7] Expected: $GSM_INSTALL_DIR/gsm/gsm (executable)"
        ls -la /opt/ | grep gsm || true
        exit 1
      fi
      
      rm -f /tmp/gempa-gsm.tar.gz || true
    fi
    
    # Verify GSM is available - use the patched gsm script
    GSM_CMD="/opt/gsm/gsm"
    if [[ -x "$GSM_CMD" ]]; then
      echo "[sc7] Using GSM from: $GSM_CMD"
      # Verify PYTHON3 is set in the GSM script
      if grep -q "^export PYTHON3=" "$GSM_CMD" 2>/dev/null; then
        echo "[sc7] GSM script has been patched with PYTHON3"
      else
        echo "[sc7] WARNING: GSM script may not have PYTHON3 set"
      fi
    else
      echo "[sc7] ERROR: GSM not found at $GSM_CMD"
      echo "[sc7] Checking /opt/gsm directory..."
      ls -la /opt/gsm 2>/dev/null || echo "[sc7] /opt/gsm does not exist"
      exit 1
    fi
    
    # Verify GSM command is executable
    if [[ -n "$GSM_CMD" ]] && [[ -x "$GSM_CMD" ]]; then
      echo "[sc7] Using GSM executable at: $GSM_CMD"
      echo "[sc7] PYTHON3 environment variable: ${PYTHON3:-NOT SET}"
      echo "[sc7] PYTHON environment variable: ${PYTHON:-NOT SET}"
      
      # Copy GSM configuration file if provided (following IPGP pattern)
      # Reference: https://github.com/IPGP/seiscomp-gui-docker/blob/main/seiscomp-gui/Dockerfile
      if [[ -f "/tmp/gsm.conf" ]] && [[ -d "$GSM_INSTALL_DIR/gsm" ]]; then
        echo "[sc7] Using provided GSM configuration file..."
        cp /tmp/gsm.conf "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
      fi
      
      # Step 4: Remove sync cache as per gempa.de instructions (before migrate/update)
      # Documentation: https://www.gempa.de/news/2021/07/gsm/
      if [[ -d "$GSM_INSTALL_DIR/gsm/sync" ]]; then
        echo "[sc7] Removing GSM sync cache (as per documentation)..."
        rm -rf "$GSM_INSTALL_DIR/gsm/sync"
      fi
      
      # Step 5: Run GSM migrate (following IPGP pattern)
      # Reference: https://github.com/IPGP/seiscomp-gui-docker/blob/main/seiscomp-gui/Dockerfile
      # Ensure PYTHON3 is explicitly set and exported before all GSM commands
      export PYTHON3="${PYTHON3:-$PYTHON3_CMD}"
      export PYTHON="${PYTHON:-$PYTHON3_CMD}"
      # Ensure python3 directory is in PATH
      PYTHON3_DIR=$(dirname "$PYTHON3_CMD")
      if [[ ":$PATH:" != *":$PYTHON3_DIR:"* ]]; then
        export PATH="$PYTHON3_DIR:$PATH"
      fi
      
      echo "[sc7] Running gsm migrate with PYTHON3=${PYTHON3}..."
      cd "$GSM_INSTALL_DIR/gsm"
      # Use the patched GSM script directly
      "$GSM_CMD" migrate || true
      
      # Step 6: Try different OS versions to find a supported one
      echo "[sc7] Checking OS compatibility..."
      # Try Ubuntu 24 first (more likely to be supported), then 22, then 20
      OS_SWITCHED=false
      for os_ver in 24 22 20; do
        if "$GSM_CMD" switch-os ubuntu "$os_ver" -y 2>&1 | grep -q "switched\|already"; then
          echo "[sc7] Switched GSM OS to ubuntu $os_ver"
          OS_SWITCHED=true
          break
        fi
      done
      if [[ "$OS_SWITCHED" == "false" ]]; then
        echo "[sc7] OS switch not needed or failed (continuing anyway)"
      fi
      
      # Step 7: Update the package cache (as per documentation)
      echo "[sc7] Updating GSM package cache with PYTHON3=${PYTHON3}..."
      # Use timeout to prevent hanging, capture output, and continue even if it fails
      UPDATE_OUTPUT=$(timeout 60 "$GSM_CMD" update 2>&1) || UPDATE_EXIT=$?
      # Filter out SSL errors and show only relevant output
      echo "$UPDATE_OUTPUT" | grep -v "SSL\|HTTPSConnectionPool\|retries exceeded\|ERROR.*http request" || true
      # Check if update actually did something or just said "Nothing to do"
      if echo "$UPDATE_OUTPUT" | grep -q "Nothing to do"; then
        echo "[sc7] GSM package cache is up to date"
      fi
      # Continue regardless of exit status
      
      # Step 8: Run setup non-interactively (skip interactive prompts)
      echo "[sc7] Running gsm setup (non-interactive)..."
      # Use yes to answer prompts, or skip setup if config exists
      if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
        echo "[sc7] GSM config already exists, skipping interactive setup"
      else
        echo "y" | timeout 10 "$GSM_CMD" setup 2>/dev/null || {
          echo "[sc7] Setup failed or timed out (continuing anyway)"
        }
      fi
      
      # Step 9: Try to find a supported release
      echo "[sc7] Checking available SeisComP releases..."
      # Try releases 7, 8, 9 in order (7 is most likely to be supported)
      RELEASE_FOUND=false
      for release in 7 8 9; do
        echo "[sc7] Trying SeisComP release $release..."
        # Update config to use this release
        if [[ -f "$GSM_INSTALL_DIR/gsm/gsm.conf" ]]; then
          sed -i "s/^release = .*/release = $release/" "$GSM_INSTALL_DIR/gsm/gsm.conf" || true
        fi
        
        # Try to install with this release (capture output to check for errors)
        INSTALL_OUTPUT=$("$GSM_CMD" install seiscomp -y 2>&1)
        INSTALL_EXIT=$?
        
        # Check if installation succeeded (no "no longer supported" or "Unable to locate" errors)
        if [[ $INSTALL_EXIT -eq 0 ]] && ! echo "$INSTALL_OUTPUT" | grep -q "no longer supported\|Unable to locate package"; then
          echo "[sc7] Successfully installed SeisComP with release $release"
          RELEASE_FOUND=true
          break
        else
          echo "$INSTALL_OUTPUT" | grep -E "ERROR|WARNING|no longer supported|Unable to locate" || true
          echo "[sc7] Release $release not available, trying next..."
        fi
      done
      
      if [[ "$RELEASE_FOUND" == "false" ]]; then
        echo "[sc7] ERROR: Could not find a supported SeisComP release"
        echo "[sc7] Attempted releases: 7, 8, 9"
        echo "[sc7] Please check GSM documentation for supported releases"
        echo "[sc7] You can also try manually: /opt/gsm/gsm list to see available packages"
        exit 1
      fi
      
      # Install additional packages if specified in GSM_PACKAGES
      if [[ -n "${GSM_PACKAGES:-}" ]]; then
        for pkg in ${GSM_PACKAGES}; do
          if [[ "$pkg" != "seiscomp" ]]; then
            echo "[sc7] Installing additional package: $pkg"
            "$GSM_CMD" install "$pkg" -y || {
              echo "[sc7] WARNING: Failed to install package: $pkg"
            }
          fi
        done
      fi
      
      # Install world map package (required for GUI applications like scmv, scolv)
      # world-minimal provides essential map data for station and event visualization
      echo "[sc7] Installing world map package (world-minimal)..."
      "$GSM_CMD" install world-minimal -y || {
        echo "[sc7] WARNING: Failed to install world-minimal package"
        echo "[sc7] GUI applications may not display maps correctly without this package"
      }
      
      # # Install mapprojections package (optional, for advanced map projections)
      # echo "[sc7] Installing mapprojections package..."
      # "$GSM_CMD" install mapprojections -y || {
      #   echo "[sc7] WARNING: Failed to install mapprojections package"
      # }
    else
      echo "[sc7] ERROR: gsm command not found or not executable after installation attempt"
      echo "[sc7] GSM_INSTALL_DIR: $GSM_INSTALL_DIR"
      echo "[sc7] GSM_BIN: $GSM_BIN"
      echo "[sc7] GSM_DIR: $GSM_DIR"
      ls -la "$GSM_INSTALL_DIR/gsm" 2>/dev/null || echo "[sc7] GSM directory does not exist"
      exit 1
    fi
  else
    echo "[sc7] ERROR: USE_GSM is not set to 1. GSM installation is required."
    exit 1
  fi
  
  # Verify SeisComP was installed
  if [[ -d "$SEISCOMP_DIR" ]]; then
    export SEISCOMP_ROOT="$SEISCOMP_DIR"
    echo "[sc7] SeisComP installation completed"
  else
    echo "[sc7] ERROR: SeisComP directory not found after installation"
    exit 1
  fi
fi

# Ensure configuration and data directories exist and are owned by sysop
# SeisComP requires specific directory structure
SEISCOMP_VAR_DIR="/opt/seiscomp/var"
SEISCOMP_PLUGINS_DIR="/opt/seiscomp/lib/plugins"
mkdir -p "$SEISCOMP_CONFIG_DIR" "$SEISCOMP_DATA_DIR" \
         "$SEISCOMP_CONFIG_DIR/init" \
         "$SEISCOMP_CONFIG_DIR/global" \
         "$SEISCOMP_CONFIG_DIR/modules" \
         "$SEISCOMP_CONFIG_DIR/descriptions" \
         "$SEISCOMP_VAR_DIR/run" \
         "$SEISCOMP_VAR_DIR/log" \
         "$SEISCOMP_PLUGINS_DIR"
chown -R sysop:sysop "$SEISCOMP_CONFIG_DIR" "$SEISCOMP_DATA_DIR" 2>/dev/null || true
chown -R sysop:sysop "$SEISCOMP_VAR_DIR" 2>/dev/null || true
# Make var/run and var/log writable by all (for GUI users like novncuser)
chmod 1777 "$SEISCOMP_VAR_DIR/run" 2>/dev/null || true
chmod 1777 "$SEISCOMP_VAR_DIR/log" 2>/dev/null || true
# Ensure database plugins are accessible in lib/plugins (SeisComP looks here)
# Some plugins are in share/plugins but need to be in lib/plugins
# Copy instead of symlink - some SeisComP versions may not follow symlinks for plugin discovery
if [[ -f "/opt/seiscomp/share/plugins/dbpostgresql.so" ]] && [[ ! -f "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" ]]; then
  cp -f /opt/seiscomp/share/plugins/dbpostgresql.so "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" 2>/dev/null || true
  echo "[sc7] Copied PostgreSQL database driver plugin to lib/plugins"
elif [[ -f "/opt/seiscomp/share/plugins/dbpostgresql.so" ]] && [[ -L "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" ]]; then
  # If it's a symlink, replace it with a copy
  rm -f "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" 2>/dev/null || true
  cp -f /opt/seiscomp/share/plugins/dbpostgresql.so "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" 2>/dev/null || true
  echo "[sc7] Replaced symlink with copy for PostgreSQL database driver plugin"
fi

SEISCOMP_BIN="${SEISCOMP_DIR}/bin/seiscomp"

# Configure SeisComP for PostgreSQL
if [[ -x "$SEISCOMP_BIN" ]]; then
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  export PATH="${SEISCOMP_DIR}/bin:${PATH}"
  
  # Set library path to include SeisComP's own libraries (may include Boost)
  # This must be set before running any SeisComP commands
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
  fi
  
  # Install SeisComP dependencies
  echo "[sc7] Installing SeisComP dependencies..."
  
  # Set library path to include SeisComP's own libraries
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
  fi
  
  # Install dependencies via SeisComP install-deps command
  # This will install Boost 1.83 and other required dependencies
  SC7_SERVICE=${SC7_SERVICE:-}
  DEPENDENCIES="base"
  
  # Add GUI dependencies if this is the noVNC container or GUI is needed
  if [[ -n "${GSM_PACKAGES:-}" ]] && echo "${GSM_PACKAGES}" | grep -q "gui\|seiscomp-gui"; then
    DEPENDENCIES="base gui"
  fi
  
  # Add PostgreSQL client dependencies (not server - we use a separate PostgreSQL container)
  # PostgreSQL client libraries are needed to connect to the database
  DEPENDENCIES="${DEPENDENCIES} postgresql-client"
  
  echo "[sc7] Running: seiscomp install-deps ${DEPENDENCIES} (as sysop user)"
  # Verify sysop user exists before using it
  if ! id -u sysop >/dev/null 2>&1; then
    echo "[sc7] ERROR: sysop user does not exist, cannot run install-deps"
    exit 1
  fi
  # Use runuser instead of su for better compatibility
  runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_BIN install-deps ${DEPENDENCIES}" 2>&1 || {
    echo "[sc7] install-deps completed (some warnings may be normal)"
  }
  
  # Update library cache
  ldconfig 2>/dev/null || true
  
  # Wait for database if we're running a service
  SC7_SERVICE=${SC7_SERVICE:-}
  if [[ -n "$SC7_SERVICE" ]]; then
    wait_for_db
    
    # Initialize database schema if scmaster is starting
    if [[ "$SC7_SERVICE" == "scmaster" ]]; then
      echo "[sc7] Initializing SeisComP database schema..."
      # Check if database is already initialized
      SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
      SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
      
      if ! PGPASSWORD="${SC7_DB_PASS_WRITE}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${SC7_DB_USER_WRITE}" -d "${SC7_DB_NAME}" -c "SELECT 1 FROM information_schema.tables WHERE table_name='PublicObject'" 2>/dev/null | grep -q 1; then
        echo "[sc7] Database schema not found, creating tables from postgres.sql (as sysop user)..."
        
        # Verify sysop user exists before using it
        if ! id -u sysop >/dev/null 2>&1; then
          echo "[sc7] ERROR: sysop user does not exist, cannot create database tables"
          exit 1
        fi
        
        # Check if postgres.sql file exists
        POSTGRES_SQL_FILE="${SEISCOMP_DIR}/share/db/postgres.sql"
        if [[ -f "$POSTGRES_SQL_FILE" ]]; then
          echo "[sc7] Creating database tables from $POSTGRES_SQL_FILE..."
          # Use admin user (database owner) to create schema as it requires ALTER DATABASE permissions
          # The postgres.sql script contains commands like ALTER DATABASE that require owner privileges
          echo "[sc7] Running postgres.sql as database owner (${POSTGRES_USER:-seiscomp})..."
          runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -f \"$POSTGRES_SQL_FILE\"" 2>&1 || {
            echo "[sc7] ERROR: Failed to create database tables from postgres.sql"
            exit 1
          }
          echo "[sc7] Database tables created successfully"
          
          # Grant permissions after tables are created (using admin user since it's the owner)
          echo "[sc7] Granting permissions to database users..."
          SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
          SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
          
          # Grant all privileges on all tables and sequences to write user
          echo "[sc7] Granting write permissions to ${SC7_DB_USER_WRITE}..."
          runuser -u sysop -- bash -c "PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -c \"GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO ${SC7_DB_USER_WRITE}; GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO ${SC7_DB_USER_WRITE}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON TABLES TO ${SC7_DB_USER_WRITE}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON SEQUENCES TO ${SC7_DB_USER_WRITE};\"" 2>&1 | grep -v "ERROR" || {
            echo "[sc7] WARNING: Failed to grant write permissions, continuing anyway..."
          }
          
          # Grant read-only permissions to read user
          echo "[sc7] Granting read permissions to ${SC7_DB_USER_READ}..."
          runuser -u sysop -- bash -c "PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -c \"GRANT SELECT ON ALL TABLES IN SCHEMA public TO ${SC7_DB_USER_READ}; GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO ${SC7_DB_USER_READ}; GRANT SELECT ON Meta TO ${SC7_DB_USER_READ}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO ${SC7_DB_USER_READ}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON SEQUENCES TO ${SC7_DB_USER_READ};\"" 2>&1 | grep -v "ERROR" || {
            echo "[sc7] WARNING: Failed to grant read permissions, continuing anyway..."
          }
        else
          echo "[sc7] WARNING: postgres.sql file not found at $POSTGRES_SQL_FILE, trying dbsync instead..."
          # Fallback to dbsync if SQL file doesn't exist
          mkdir -p "$SEISCOMP_CONFIG_DIR/init"
          chown sysop:sysop "$SEISCOMP_CONFIG_DIR/init" 2>/dev/null || true
          echo '' | runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && echo '' | $SEISCOMP_BIN dbsync" 2>&1 || {
            echo "[sc7] dbsync failed, trying setup with non-interactive mode..."
            echo -e "\n\n\n\n" | runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_BIN setup" 2>&1 || true
          }
        fi
      else
        echo "[sc7] Database schema already exists"
        # Verify and update schema version if needed (runs update-config to check for migrations)
        echo "[sc7] Verifying database schema version..."
        runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && /opt/seiscomp/bin/seiscomp update-config 2>&1" | grep -E "(schema|version|migration|up to date)" || true
        echo "[sc7] Schema verification complete"
      fi
      
      # Run seiscomp setup non-interactively to initialize default configuration values
      # This follows the official getting started guide: https://www.seiscomp.de/doc/base/getting-started.html
      # seiscomp setup initializes: Agency ID, Datacenter ID, Organization, EventID Prefix, logging backend, etc.
      echo "[sc7] Running seiscomp setup to initialize default configuration values..."
      echo "[sc7] This will set up default values for Agency ID, Datacenter ID, Organization, etc."
      
      # Prepare non-interactive answers for seiscomp setup
      # Format: Agency ID, Datacenter ID, Organization, EventID Prefix, Enable DB [yes], DB backend [1=postgresql], 
      #         Create DB [no], Run as super user [yes], Drop existing DB [no], 
      #         DB name, DB hostname, DB rw user, DB rw password, DB public hostname, DB ro user, DB ro password
      SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
      SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
      SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
      SC7_DB_PASS_READ="${SC7_DB_PASS_READ:-seiscomp_ro}"
      
      # Create input for non-interactive setup
      # Format matches seiscomp setup prompts in order:
      # 1. Agency ID [] (empty = default)
      # 2. Datacenter ID [] (empty = default)
      # 3. Organization string [] (empty = default)
      # 4. EventID Prefix [] (empty = default)
      # 5. Enable database storage [yes]
      # 6. Database backend [0=mysql, 1=postgresql, 2=sqlite3] -> 1 for postgresql
      # 7. Create database [yes] -> no (we already created it)
      # 8. Run as super user [yes]
      # 9. Drop existing database [no]
      # 10. Database name [seiscomp]
      # 11. Database hostname [localhost] -> db (Docker service name)
      # 12. Database read-write user [sysop]
      # 13. Database read-write password [sysop]
      # 14. Database public hostname [localhost] -> db (Docker service name)
      # 15. Database read-only user [sysop]
      # 16. Database read-only password [sysop]
      # 17. Command [P=Proceed]
      SETUP_INPUT=$(cat <<SETUP_EOF

${SC7_AGENCY_ID:-}
${SC7_DATACENTER_ID:-}
${SC7_ORGANIZATION:-}
${SC7_EVENTID_PREFIX:-}
yes
1
no
yes
no
${SC7_DB_NAME}
${SC7_DB_HOST}
${SC7_DB_USER_WRITE}
${SC7_DB_PASS_WRITE}
${SC7_DB_HOST}
${SC7_DB_USER_READ}
${SC7_DB_PASS_READ}
P
SETUP_EOF
)
      
      # Run setup non-interactively (only if config doesn't exist or SC7_OVERWRITE_CONFIG is true)
      if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SEISCOMP_CONFIG_DIR/global.cfg" ]]; then
        echo "[sc7] Running seiscomp setup with provided parameters..."
        echo "$SETUP_INPUT" | runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_BIN setup" 2>&1 | grep -E "(setup|configuration|Agency|Datacenter|Organization|database|finished)" || {
          echo "[sc7] WARNING: seiscomp setup may have encountered issues, but continuing..."
        }
        echo "[sc7] seiscomp setup completed"
      else
        echo "[sc7] Skipping seiscomp setup (global.cfg already exists and SC7_OVERWRITE_CONFIG=false)"
        echo "[sc7] To re-run setup, set SC7_OVERWRITE_CONFIG=true"
      fi
    fi
    
    # Configure database connection in SeisComP
    # Use write user for services that need write access (scmaster, etc.)
    # Use read-only user for services that only need read access
    if [[ -d "$SEISCOMP_CONFIG_DIR" ]]; then
      mkdir -p "$SEISCOMP_CONFIG_DIR/global"
      
      # Write database configuration (if needed)
      # Generate if: file doesn't exist, is empty, or SC7_OVERWRITE_CONFIG=true
      # Preserve if: file exists and has content
      DATABASE_CFG="$SEISCOMP_CONFIG_DIR/global/database.cfg"
      
      if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$DATABASE_CFG" ]] || [[ ! -s "$DATABASE_CFG" ]]; then
        if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]]; then
          echo "[sc7] Creating/updating database.cfg (SC7_OVERWRITE_CONFIG=true - forcing regeneration)..."
        elif [[ ! -f "$DATABASE_CFG" ]]; then
          echo "[sc7] Creating new database.cfg (file doesn't exist)..."
        elif [[ ! -s "$DATABASE_CFG" ]]; then
          echo "[sc7] Regenerating database.cfg (file is empty)..."
        fi
        
        # Determine which database user to use based on service
        # scmaster needs write access, others can use read-only
        if [[ "$SC7_SERVICE" == "scmaster" ]]; then
          DB_USER="${SC7_DB_USER_WRITE:-seiscomp_rw}"
          DB_PASS="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
          echo "[sc7] Using write database user: $DB_USER"
        else
          DB_USER="${SC7_DB_USER_READ:-seiscomp_ro}"
          DB_PASS="${SC7_DB_PASS_READ:-seiscomp_ro}"
          echo "[sc7] Using read-only database user: $DB_USER"
        fi
        
        cat > "$SEISCOMP_CONFIG_DIR/global/database.cfg" <<EOF
type = "postgresql"
parameters.host = "${SC7_DB_HOST}"
parameters.port = "${SC7_DB_PORT}"
parameters.database = "${SC7_DB_NAME}"
parameters.user = "${DB_USER}"
parameters.password = "${DB_PASS}"
EOF
        chown sysop:sysop "$SEISCOMP_CONFIG_DIR/global/database.cfg" 2>/dev/null || true
        echo "[sc7] Database configuration written to $SEISCOMP_CONFIG_DIR/global/database.cfg"
      else
        echo "[sc7] Preserving existing database.cfg (file exists and has content)"
        echo "[sc7]   - $DATABASE_CFG"
        echo "[sc7]   (Set SC7_OVERWRITE_CONFIG=true to force regeneration)"
      fi
    fi
  fi
fi

# Optional microservice runner
SC7_SERVICE=${SC7_SERVICE:-}
SC7_MESSAGING_HOST=${SC7_MESSAGING_HOST:-scmaster}
SC7_MESSAGING_QUEUE=${SC7_MESSAGING_QUEUE:-production}
SC7_EXTRA_ARGS=${SC7_EXTRA_ARGS:-}

if [[ -n "$SC7_SERVICE" && -x "$SEISCOMP_BIN" ]]; then
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  export PATH="${SEISCOMP_DIR}/bin:${PATH}"
  
  # Set library path to include SeisComP's own libraries (may include Boost)
  # This is critical for finding Boost 1.83 libraries
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
    # Also add to system library paths
    if [[ ! -f /etc/ld.so.conf.d/seiscomp.conf ]]; then
      echo "${SEISCOMP_DIR}/lib" > /etc/ld.so.conf.d/seiscomp.conf 2>/dev/null || true
      ldconfig 2>/dev/null || true
    fi
  fi
  
  # Verify Boost 1.83 is accessible before launching
  if ! ldconfig -p 2>/dev/null | grep -q "libboost_thread.so.1.83" && [[ ! -f "${SEISCOMP_DIR}/lib/libboost_thread.so.1.83.0" ]]; then
    echo "[sc7] WARNING: Boost 1.83 not found. Service may fail to start."
    echo "[sc7] Attempting to use SeisComP install-deps to install Boost..."
    if id -u sysop >/dev/null 2>&1; then
      runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_BIN install-deps base" 2>&1 | head -20 || true
    fi
    ldconfig 2>/dev/null || true
  fi
  
  echo "[sc7] launching service: $SC7_SERVICE (as sysop user)"
  # Prepare environment for sysop user
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  export PATH="${SEISCOMP_DIR}/bin:${PATH}"
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
  fi
  
  # Set up environment for sysop user in their home directory
  mkdir -p /home/sysop
  cat > /home/sysop/.seiscomp_env <<EOF
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:\${PATH}"
export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}"
EOF
  chown sysop:sysop /home/sysop/.seiscomp_env
  
  # Verify the service binary exists and is executable
  if [[ "$SC7_SERVICE" == "scmaster" ]]; then
    SERVICE_CMD="$SEISCOMP_BIN exec scmaster $SC7_EXTRA_ARGS"
  else
    SERVICE_CMD="$SEISCOMP_BIN exec $SC7_SERVICE -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS"
  fi
  
  echo "[sc7] Service command: $SERVICE_CMD"
  echo "[sc7] SEISCOMP_ROOT: $SEISCOMP_ROOT"
  echo "[sc7] PATH: $PATH"
  echo "[sc7] LD_LIBRARY_PATH: ${LD_LIBRARY_PATH:-not set}"
  
  # Verify database connection before starting
  if [[ "$SC7_SERVICE" == "scmaster" ]]; then
    echo "[sc7] Verifying database connection before starting scmaster..."
    DB_USER="${SC7_DB_USER_WRITE:-seiscomp_rw}"
    DB_PASS="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
    if PGPASSWORD="$DB_PASS" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "$DB_USER" -d "${SC7_DB_NAME}" -c '\q' 2>&1; then
      echo "[sc7] Database connection verified"
    else
      echo "[sc7] WARNING: Database connection test failed, but continuing..."
    fi
  fi
  
  # Check if the seiscomp binary exists
  if [[ ! -x "$SEISCOMP_BIN" ]]; then
    echo "[sc7] ERROR: SeisComP binary not found or not executable: $SEISCOMP_BIN"
    exit 1
  fi
  
  # Launch the service with error output visible
  echo "[sc7] Starting $SC7_SERVICE..."
  
  # For scmaster, check if it needs initialization first
  if [[ "$SC7_SERVICE" == "scmaster" ]]; then
    # Check if scmaster config exists
    # Note: Config files are created in /opt/seiscomp/etc which is shared via volume mount
    # All containers mount ./config:/opt/seiscomp/etc, so config files are automatically shared
    echo "[sc7] Checking for required config files..."
    echo "[sc7]   database.cfg: $([ -f "$SEISCOMP_CONFIG_DIR/global/database.cfg" ] && echo 'exists' || echo 'missing')"
    echo "[sc7]   init/scmaster.cfg: $([ -f "$SEISCOMP_CONFIG_DIR/init/scmaster.cfg" ] && echo 'exists' || echo 'missing')"
    
    # Create/update scmaster.cfg with queue configuration (if needed)
    # NOTE: Config files are created in /opt/seiscomp/etc which is shared across all containers
    # via the volume mount: ./config:/opt/seiscomp/etc
    # scmaster looks for config in etc/scmaster.cfg OR etc/init/scmaster.cfg
    # Create it in both locations to be sure
    mkdir -p "$SEISCOMP_CONFIG_DIR/init"
    
    # Check if we should overwrite existing config files
    # Generate if: file doesn't exist, is empty, or SC7_OVERWRITE_CONFIG=true
    # Preserve if: file exists and has content
    SCMASTER_CFG="$SEISCOMP_CONFIG_DIR/scmaster.cfg"
    SCMASTER_CFG_INIT="$SEISCOMP_CONFIG_DIR/init/scmaster.cfg"
    
    # Check if file exists and has content (non-empty)
    FILE_EXISTS_AND_HAS_CONTENT=false
    if [[ -f "$SCMASTER_CFG" ]] && [[ -s "$SCMASTER_CFG" ]]; then
      FILE_EXISTS_AND_HAS_CONTENT=true
    fi
    
    if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SCMASTER_CFG" ]] || [[ ! -s "$SCMASTER_CFG" ]]; then
      if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]]; then
        echo "[sc7] Creating/updating scmaster.cfg (SC7_OVERWRITE_CONFIG=true - forcing regeneration)..."
      elif [[ ! -f "$SCMASTER_CFG" ]]; then
        echo "[sc7] Creating new scmaster.cfg (file doesn't exist)..."
      elif [[ ! -s "$SCMASTER_CFG" ]]; then
        echo "[sc7] Regenerating scmaster.cfg (file is empty)..."
      fi
      
      # Create config in etc/scmaster.cfg (primary location)
      # According to SeisComP documentation: https://docs.gempa.de/seiscomp/current/
      # The correct format is: queues = production (not [queues] section)
      echo "[sc7] Creating $SEISCOMP_CONFIG_DIR/scmaster.cfg with correct queue format..."
    # Expand variables before writing config (SeisComP config files don't support shell variables)
    SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
    SC7_DB_PASS_READ="${SC7_DB_PASS_READ:-seiscomp_ro}"
    SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
    SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
    SC7_DB_HOST="${SC7_DB_HOST:-db}"
    SC7_DB_PORT="${SC7_DB_PORT:-5432}"
    SC7_DB_NAME="${SC7_DB_NAME:-seiscomp}"
    cat > "$SEISCOMP_CONFIG_DIR/scmaster.cfg" <<SCMASTER_EOF
port = 18180
messaging.enable = true

# Queue configuration (required for scmaster to start)
queues = production

    # Configure messaging groups for the production queue
    # GUI applications like scolv need the LOCATION group
    # Note: STATUS_GROUP is built-in and should not be explicitly listed
    queues.production.groups = AMPLITUDE, PICK, LOCATION, MAGNITUDE, FOCMECH, EVENT, QC, PUBLICATION, GUI, INVENTORY, CONFIG, LOGGING, SERVICE_REQUEST, SERVICE_PROVIDE

# Database connection for scmaster
database = postgresql://${SC7_DB_USER_WRITE}:${SC7_DB_PASS_WRITE}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}

# Database proxy enabled for GUI applications
# When enabled, GUI applications receive "proxy://" URL and connect via WebSocket
# This allows GUI apps to access the database through scmaster without direct DB access
# https://www.seiscomp.de/doc/apps/scmaster.html
queues.production.processors.messages.dbstore.proxy = true
SCMASTER_EOF
      chown sysop:sysop "$SEISCOMP_CONFIG_DIR/scmaster.cfg" 2>/dev/null || true
      
      # Also create in etc/init/scmaster.cfg (backup location)
      echo "[sc7] Creating $SEISCOMP_CONFIG_DIR/init/scmaster.cfg with correct queue format..."
      cat > "$SEISCOMP_CONFIG_DIR/init/scmaster.cfg" <<SCMASTER_INIT_EOF
# Interface configuration (per official documentation)
interface.bind = 0.0.0.0:18180
messaging.enable = true

# Queue configuration (required for scmaster to start)
queues = production

# Configure messaging groups for the production queue
# GUI applications like scolv need the LOCATION group
# Note: STATUS_GROUP is built-in and should not be explicitly listed
queues.production.groups = AMPLITUDE, PICK, LOCATION, MAGNITUDE, FOCMECH, EVENT, QC, PUBLICATION, GUI, INVENTORY, CONFIG, LOGGING, SERVICE_REQUEST, SERVICE_PROVIDE

# Database processor configuration (per official documentation)
# https://www.seiscomp.de/doc/apps/scmaster.html
queues.production.processors.messages = dbstore

# Database connection for scmaster (per queue, per official documentation)
# read: connection reported to clients (must be reachable from client machines)
# write: private connection for scmaster (can use localhost if DB is on same machine)
queues.production.processors.messages.dbstore.read = ${SC7_DB_USER_READ}:${SC7_DB_PASS_READ}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}
queues.production.processors.messages.dbstore.write = ${SC7_DB_USER_WRITE}:${SC7_DB_PASS_WRITE}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}

# Database proxy enabled for GUI applications
# When enabled, GUI applications receive "proxy://" URL and connect via WebSocket
# This allows GUI apps to access the database through scmaster without direct DB access
# https://www.seiscomp.de/doc/apps/scmaster.html
queues.production.processors.messages.dbstore.proxy = true
SCMASTER_INIT_EOF
      
      chown sysop:sysop "$SEISCOMP_CONFIG_DIR/init/scmaster.cfg" 2>/dev/null || true
    else
      echo "[sc7] Preserving existing scmaster.cfg files (set SC7_OVERWRITE_CONFIG=true to regenerate)"
      echo "[sc7]   - $SCMASTER_CFG"
      echo "[sc7]   - $SCMASTER_CFG_INIT"
    fi
    
    # Verify the config files were created correctly and show them
    echo "[sc7] Verifying config files:"
    if [[ -f "$SEISCOMP_CONFIG_DIR/scmaster.cfg" ]]; then
      echo "[sc7]   $SEISCOMP_CONFIG_DIR/scmaster.cfg exists:"
      cat "$SEISCOMP_CONFIG_DIR/scmaster.cfg" | sed 's/^/[sc7]     /' || echo "[sc7]     ERROR: Failed to read"
    else
      echo "[sc7]   WARNING: $SEISCOMP_CONFIG_DIR/scmaster.cfg not found!"
    fi
    
    if [[ -f "$SEISCOMP_CONFIG_DIR/init/scmaster.cfg" ]]; then
      echo "[sc7]   $SEISCOMP_CONFIG_DIR/init/scmaster.cfg exists:"
      cat "$SEISCOMP_CONFIG_DIR/init/scmaster.cfg" | sed 's/^/[sc7]     /' || echo "[sc7]     ERROR: Failed to read"
    else
      echo "[sc7]   WARNING: $SEISCOMP_CONFIG_DIR/init/scmaster.cfg not found!"
    fi
    
    # List config directory structure
    echo "[sc7] Config directory structure:"
    ls -la "$SEISCOMP_CONFIG_DIR" 2>/dev/null | head -10 || echo "[sc7]   Config directory not accessible"
    ls -la "$SEISCOMP_CONFIG_DIR/init" 2>/dev/null | head -5 || echo "[sc7]   Init directory not accessible"
    
    # Verify the scmaster binary exists
    if [[ ! -f "${SEISCOMP_DIR}/bin/scmaster" ]]; then
      echo "[sc7] ERROR: scmaster binary not found at ${SEISCOMP_DIR}/bin/scmaster"
      echo "[sc7] Available binaries in ${SEISCOMP_DIR}/bin:"
      ls -la "${SEISCOMP_DIR}/bin" 2>/dev/null | head -20 || echo "[sc7]   Bin directory not accessible"
      exit 1
    fi
    
    # Test if seiscomp exec works at all
    echo "[sc7] Testing seiscomp exec command..."
    TEST_OUTPUT=$(runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && $SEISCOMP_BIN --help 2>&1" 2>&1 | head -5) || true
    if [[ -n "$TEST_OUTPUT" ]]; then
      echo "[sc7] seiscomp --help output:"
      echo "$TEST_OUTPUT"
    fi
    
    # Test database connection one more time
    echo "[sc7] Final database connection test..."
    if ! PGPASSWORD="$DB_PASS" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "$DB_USER" -d "${SC7_DB_NAME}" -c '\q' 2>&1; then
      echo "[sc7] ERROR: Final database connection test failed!"
      exit 1
    fi
  fi
  
  # Create a launch script that captures all output
  LAUNCH_SCRIPT="/tmp/launch_service.sh"
  cat > "$LAUNCH_SCRIPT" <<'LAUNCH_EOF'
#!/bin/bash
# Enable debugging
set -x
# Disable buffering for immediate output
export PYTHONUNBUFFERED=1
# Source environment
source /home/sysop/.seiscomp_env
# Print environment for debugging
echo "[sc7] Environment variables:"
echo "  SEISCOMP_ROOT=${SEISCOMP_ROOT}"
echo "  PATH=${PATH}"
echo "  LD_LIBRARY_PATH=${LD_LIBRARY_PATH:-not set}"
LAUNCH_EOF
  
  if [[ "$SC7_SERVICE" == "scmaster" ]]; then
    # Start scmaster directly to see actual errors
    echo "echo '[sc7] Starting scmaster directly (not via seiscomp exec) to capture errors...'" >> "$LAUNCH_SCRIPT"
    echo "echo '[sc7] Running: ${SEISCOMP_DIR}/bin/scmaster --verbosity=4 --console=1 $SC7_EXTRA_ARGS'" >> "$LAUNCH_SCRIPT"
    echo "# Run scmaster directly - seiscomp exec may be hiding errors" >> "$LAUNCH_SCRIPT"
    echo "exec ${SEISCOMP_DIR}/bin/scmaster --verbosity=4 --console=1 $SC7_EXTRA_ARGS 2>&1" >> "$LAUNCH_SCRIPT"
  else
    echo "exec $SEISCOMP_BIN exec $SC7_SERVICE -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS 2>&1" >> "$LAUNCH_SCRIPT"
  fi
  
  chmod +x "$LAUNCH_SCRIPT"
  chown sysop:sysop "$LAUNCH_SCRIPT" 2>/dev/null || true
  
  echo "[sc7] Executing service command (all output including errors will be visible)..."
  echo "[sc7] Launch script contents:"
  cat "$LAUNCH_SCRIPT" | sed 's/^/[sc7]   /'
  
  # Run without exec first to see if there are immediate errors
  echo "[sc7] Running service..."
  exec runuser -u sysop -- bash -x "$LAUNCH_SCRIPT" 2>&1
fi

echo "[sc7] Container is ready. Attach and run SeisComP configuration as needed."
sleep infinity
