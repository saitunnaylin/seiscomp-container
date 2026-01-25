#!/usr/bin/env bash
# Common entrypoint functions for all SeisComP services
# This script is sourced by module-specific entrypoints

set -euo pipefail

# Common variables
SEISCOMP_DIR="/opt/seiscomp"
SEISCOMP_CONFIG_DIR="/opt/seiscomp/etc"
SEISCOMP_DATA_DIR="/opt/seiscomp/data"
SC7_OVERWRITE_CONFIG="${SC7_OVERWRITE_CONFIG:-false}"

# Setup sysop user
setup_sysop_user() {
  echo "[sc7] Setting up sysop user..."
  
  if ! id -u sysop >/dev/null 2>&1; then
    echo "[sc7] Creating sysop user..."
    useradd -m -s /bin/bash -u 1000 sysop 2>&1 || {
      echo "[sc7] WARNING: useradd failed, trying alternative method..."
      useradd -m -s /bin/bash sysop 2>&1 || {
        echo "[sc7] ERROR: Failed to create sysop user"
        exit 1
      }
    }
    echo "[sc7] sysop user created successfully"
  else
    echo "[sc7] sysop user already exists"
  fi

  if ! id -u sysop >/dev/null 2>&1; then
    echo "[sc7] ERROR: sysop user does not exist after creation attempt"
    exit 1
  fi

  if [[ ! -d /home/sysop ]]; then
    echo "[sc7] Creating home directory for sysop user..."
    mkdir -p /home/sysop
    chown sysop:sysop /home/sysop
  fi

  if ! grep -q "^sysop.*NOPASSWD" /etc/sudoers 2>/dev/null; then
    echo "[sc7] Configuring passwordless sudo for sysop user..."
    if ! command -v sudo >/dev/null 2>&1; then
      apt-get update && apt-get install -y sudo && rm -rf /var/lib/apt/lists/*
    fi
    echo "sysop ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers || {
      echo "[sc7] WARNING: Failed to configure sudo, install-deps may fail"
    }
  fi

  chown -R sysop:sysop /opt/seiscomp /opt/gsm 2>/dev/null || true
}

# Wait for database
wait_for_db() {
  echo "[sc7] Waiting for PostgreSQL database to be ready..."
  SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
  SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
  
  if ! command -v psql >/dev/null 2>&1; then
    echo "[sc7] ERROR: psql command not found. Installing postgresql-client..."
    apt-get update -qq && apt-get install -y -qq postgresql-client >/dev/null 2>&1 || {
      echo "[sc7] ERROR: Failed to install postgresql-client"
      exit 1
    }
  fi
  
  echo "[sc7] Database connection parameters:"
  echo "[sc7]   Host: ${SC7_DB_HOST}"
  echo "[sc7]   Port: ${SC7_DB_PORT}"
  echo "[sc7]   Database: ${SC7_DB_NAME}"
  echo "[sc7]   Admin User: ${POSTGRES_USER:-seiscomp}"
  
  MAX_RETRIES=60
  RETRY_COUNT=0
  while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    DB_OUTPUT=$(PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c '\q' 2>&1) && DB_SUCCESS=0 || DB_SUCCESS=1
    
    if [ $DB_SUCCESS -eq 0 ]; then
      echo "[sc7] Database is accepting connections"
      break
    else
      RETRY_COUNT=$((RETRY_COUNT + 1))
      if [ $RETRY_COUNT -eq 1 ] || [ $((RETRY_COUNT % 5)) -eq 0 ]; then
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
    exit 1
  fi
  
  USER_EXISTS=$(PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -tAc "SELECT 1 FROM pg_roles WHERE rolname='${SC7_DB_USER_WRITE}'" 2>&1 | grep -v "ERROR" | head -1 || echo "0")
  
  if [[ "$USER_EXISTS" != "1" ]]; then
    echo "[sc7] Database users do not exist, creating them..."
    if PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "CREATE USER ${SC7_DB_USER_READ:-seiscomp_ro} WITH PASSWORD '${SC7_DB_PASS_READ:-seiscomp_ro}';" 2>&1; then
      echo "[sc7] Created read-only user: ${SC7_DB_USER_READ:-seiscomp_ro}"
    fi
    PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "GRANT CONNECT ON DATABASE ${SC7_DB_NAME} TO ${SC7_DB_USER_READ:-seiscomp_ro}; GRANT USAGE ON SCHEMA public TO ${SC7_DB_USER_READ:-seiscomp_ro};" 2>&1 | grep -v "ERROR" || true
    
    if PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "CREATE USER ${SC7_DB_USER_WRITE} WITH PASSWORD '${SC7_DB_PASS_WRITE}';" 2>&1; then
      echo "[sc7] Created write user: ${SC7_DB_USER_WRITE}"
    fi
    PGPASSWORD="${POSTGRES_PASSWORD:-seiscomp}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${POSTGRES_USER:-seiscomp}" -d "${SC7_DB_NAME}" -c "GRANT ALL PRIVILEGES ON DATABASE ${SC7_DB_NAME} TO ${SC7_DB_USER_WRITE}; GRANT ALL PRIVILEGES ON SCHEMA public TO ${SC7_DB_USER_WRITE};" 2>&1 | grep -v "ERROR" || true
  fi
  
  RETRY_COUNT=0
  while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    DB_OUTPUT=$(PGPASSWORD="${SC7_DB_PASS_WRITE}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${SC7_DB_USER_WRITE}" -d "${SC7_DB_NAME}" -c '\q' 2>&1) && DB_SUCCESS=0 || DB_SUCCESS=1
    
    if [ $DB_SUCCESS -eq 0 ]; then
      echo "[sc7] Successfully connected with write user"
      break
    else
      RETRY_COUNT=$((RETRY_COUNT + 1))
      sleep 2
    fi
  done
  
  if [ $RETRY_COUNT -ge $MAX_RETRIES ]; then
    echo "[sc7] ERROR: Failed to connect with write user after $MAX_RETRIES attempts"
    exit 1
  fi
  
  echo "[sc7] Database is ready!"
}

# Verify SeisComP installation
verify_seiscomp() {
  if [[ -d "$SEISCOMP_DIR" ]] && [[ -x "$SEISCOMP_DIR/bin/seiscomp" ]]; then
    export SEISCOMP_ROOT="$SEISCOMP_DIR"
    echo "[sc7] Found SeisComP installation at $SEISCOMP_DIR (from base image)"
  else
    echo "[sc7] ERROR: SeisComP not found in base image!"
    echo "[sc7] Please rebuild the base image: docker-compose build base"
    exit 1
  fi
}

# Setup directories
setup_directories() {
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
  chmod 1777 "$SEISCOMP_VAR_DIR/run" 2>/dev/null || true
  chmod 1777 "$SEISCOMP_VAR_DIR/log" 2>/dev/null || true
  
  if [[ -f "/opt/seiscomp/share/plugins/dbpostgresql.so" ]] && [[ ! -f "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" ]]; then
    cp -f /opt/seiscomp/share/plugins/dbpostgresql.so "$SEISCOMP_PLUGINS_DIR/dbpostgresql.so" 2>/dev/null || true
    echo "[sc7] Copied PostgreSQL database driver plugin to lib/plugins"
  fi
}

# Install dependencies
install_dependencies() {
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  export PATH="${SEISCOMP_DIR}/bin:${PATH}"
  
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
  fi
  
  echo "[sc7] Installing SeisComP dependencies..."
  
  DEPENDENCIES="base postgresql-client"
  if [[ -n "${GSM_PACKAGES:-}" ]] && echo "${GSM_PACKAGES}" | grep -q "gui\|seiscomp-gui"; then
    DEPENDENCIES="base gui postgresql-client"
  fi
  
  echo "[sc7] Running: seiscomp install-deps ${DEPENDENCIES} (as sysop user)"
  if ! id -u sysop >/dev/null 2>&1; then
    echo "[sc7] ERROR: sysop user does not exist, cannot run install-deps"
    exit 1
  fi
  
  INSTALL_OUTPUT=$(runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_DIR/bin/seiscomp install-deps ${DEPENDENCIES}" 2>&1) || INSTALL_EXIT=$?
  
  if echo "$INSTALL_OUTPUT" | grep -q "libmysqlclient.*Unable to locate"; then
    echo "[sc7] WARNING: MySQL client library not found (this is OK if using PostgreSQL only)"
  elif echo "$INSTALL_OUTPUT" | grep -q "error: installation failed"; then
    echo "[sc7] WARNING: Some dependencies failed to install, but continuing..."
  else
    echo "[sc7] install-deps completed"
  fi
  
  ldconfig 2>/dev/null || true
}

# Setup environment
setup_environment() {
  export SEISCOMP_ROOT="$SEISCOMP_DIR"
  export PATH="${SEISCOMP_DIR}/bin:${PATH}"
  if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
    export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
    if [[ ! -f /etc/ld.so.conf.d/seiscomp.conf ]]; then
      echo "${SEISCOMP_DIR}/lib" > /etc/ld.so.conf.d/seiscomp.conf 2>/dev/null || true
      ldconfig 2>/dev/null || true
    fi
  fi
  
  mkdir -p /home/sysop
  cat > /home/sysop/.seiscomp_env <<EOF
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:\${PATH}"
export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}"
EOF
  chown sysop:sysop /home/sysop/.seiscomp_env
}

# Configure database connection
configure_database() {
  if [[ -d "$SEISCOMP_CONFIG_DIR" ]]; then
    mkdir -p "$SEISCOMP_CONFIG_DIR/global"
    
    DATABASE_CFG="$SEISCOMP_CONFIG_DIR/global/database.cfg"
    
    if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$DATABASE_CFG" ]] || [[ ! -s "$DATABASE_CFG" ]]; then
      # Determine which database user to use based on service
      if [[ "${SC7_SERVICE:-}" == "scmaster" ]]; then
        DB_USER="${SC7_DB_USER_WRITE:-seiscomp_rw}"
        DB_PASS="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
      else
        DB_USER="${SC7_DB_USER_READ:-seiscomp_ro}"
        DB_PASS="${SC7_DB_PASS_READ:-seiscomp_ro}"
      fi
      
      cat > "$DATABASE_CFG" <<EOF
type = "postgresql"
parameters.host = "${SC7_DB_HOST}"
parameters.port = "${SC7_DB_PORT}"
parameters.database = "${SC7_DB_NAME}"
parameters.user = "${DB_USER}"
parameters.password = "${DB_PASS}"
EOF
      chown sysop:sysop "$DATABASE_CFG" 2>/dev/null || true
      echo "[sc7] Database configuration written to $DATABASE_CFG"
    fi
  fi
}
