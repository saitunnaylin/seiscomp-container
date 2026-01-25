#!/usr/bin/env bash
set -euo pipefail

echo "[scmaster] Starting scmaster service"
echo "[scmaster] DB: ${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}"

# Source common functions
source /usr/local/bin/entrypoint-common.sh

# Run common setup
setup_sysop_user
verify_seiscomp
setup_directories
install_dependencies
setup_environment
wait_for_db

# Initialize database schema (only scmaster does this)
echo "[scmaster] Initializing SeisComP database schema..."
SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"

if ! PGPASSWORD="${SC7_DB_PASS_WRITE}" psql -h "${SC7_DB_HOST}" -p "${SC7_DB_PORT}" -U "${SC7_DB_USER_WRITE}" -d "${SC7_DB_NAME}" -c "SELECT 1 FROM information_schema.tables WHERE table_name='PublicObject'" 2>/dev/null | grep -q 1; then
  echo "[scmaster] Database schema not found, creating tables..."
  POSTGRES_SQL_FILE="${SEISCOMP_DIR}/share/db/postgres.sql"
  if [[ -f "$POSTGRES_SQL_FILE" ]]; then
    runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -f \"$POSTGRES_SQL_FILE\"" 2>&1 || {
      echo "[scmaster] ERROR: Failed to create database tables"
      exit 1
    }
    
    SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
    runuser -u sysop -- bash -c "PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -c \"GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO ${SC7_DB_USER_WRITE}; GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO ${SC7_DB_USER_WRITE}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON TABLES TO ${SC7_DB_USER_WRITE}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL PRIVILEGES ON SEQUENCES TO ${SC7_DB_USER_WRITE};\"" 2>&1 | grep -v "ERROR" || true
    runuser -u sysop -- bash -c "PGPASSWORD=\"${POSTGRES_PASSWORD:-seiscomp}\" psql -h \"${SC7_DB_HOST}\" -p \"${SC7_DB_PORT}\" -U \"${POSTGRES_USER:-seiscomp}\" -d \"${SC7_DB_NAME}\" -c \"GRANT SELECT ON ALL TABLES IN SCHEMA public TO ${SC7_DB_USER_READ}; GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO ${SC7_DB_USER_READ}; GRANT SELECT ON Meta TO ${SC7_DB_USER_READ}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO ${SC7_DB_USER_READ}; ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON SEQUENCES TO ${SC7_DB_USER_READ};\"" 2>&1 | grep -v "ERROR" || true
  fi
fi

# Run seiscomp setup
GLOBAL_CFG_EXISTS=false
if [[ -f "$SEISCOMP_CONFIG_DIR/global.cfg" ]] || [[ -f "$SEISCOMP_CONFIG_DIR/global/global.cfg" ]]; then
  GLOBAL_CFG_EXISTS=true
fi

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ "$GLOBAL_CFG_EXISTS" == "false" ]]; then
  echo "[scmaster] Running seiscomp setup..."
  SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
  SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
  SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
  SC7_DB_PASS_READ="${SC7_DB_PASS_READ:-seiscomp_ro}"
  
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
  
  SETUP_OUTPUT=$(echo "$SETUP_INPUT" | runuser -u sysop -- bash -c "export SEISCOMP_ROOT=\"$SEISCOMP_DIR\" && export PATH=\"${SEISCOMP_DIR}/bin:\${PATH}\" && export LD_LIBRARY_PATH=\"${SEISCOMP_DIR}/lib:\${LD_LIBRARY_PATH:-}\" && $SEISCOMP_DIR/bin/seiscomp setup" 2>&1)
  echo "$SETUP_OUTPUT" | grep -E "(setup|configuration|finished)" || true
fi

# Configure database
configure_database

# Configure scmaster
mkdir -p "$SEISCOMP_CONFIG_DIR/init"
SCMASTER_CFG="$SEISCOMP_CONFIG_DIR/scmaster.cfg"

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SCMASTER_CFG" ]] || [[ ! -s "$SCMASTER_CFG" ]]; then
  echo "[scmaster] Creating scmaster.cfg..."
  SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
  SC7_DB_PASS_READ="${SC7_DB_PASS_READ:-seiscomp_ro}"
  SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
  SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
  SC7_DB_HOST="${SC7_DB_HOST:-db}"
  SC7_DB_PORT="${SC7_DB_PORT:-5432}"
  SC7_DB_NAME="${SC7_DB_NAME:-seiscomp}"
  
  cat > "$SCMASTER_CFG" <<SCMASTER_EOF
# Interface configuration
interface.bind = 0.0.0.0:18180
messaging.enable = true

# Queue configuration
queues = production

# Configure messaging groups
queues.production.groups = AMPLITUDE, PICK, LOCATION, MAGNITUDE, FOCMECH, EVENT, QC, PUBLICATION, GUI, INVENTORY, CONFIG, LOGGING, SERVICE_REQUEST, SERVICE_PROVIDE

# Load required plugins
core.plugins = dbpostgresql
queues.production.plugins = dbstore

# Database processor configuration
queues.production.processors.messages = dbstore

# Database connections
queues.production.processors.messages.dbstore.read = ${SC7_DB_USER_READ}:${SC7_DB_PASS_READ}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}
queues.production.processors.messages.dbstore.write = ${SC7_DB_USER_WRITE}:${SC7_DB_PASS_WRITE}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}
queues.production.processors.messages.dbstore.driver = postgresql
queues.production.processors.messages.dbstore.proxy = true

# Legacy database connection
database = postgresql://${SC7_DB_USER_WRITE}:${SC7_DB_PASS_WRITE}@${SC7_DB_HOST}:${SC7_DB_PORT}/${SC7_DB_NAME}
SCMASTER_EOF
  
  chown sysop:sysop "$SCMASTER_CFG" 2>/dev/null || true
fi

# Start scmaster
echo "[scmaster] Starting scmaster service..."
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:${PATH}"
if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
  export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
fi

SC7_EXTRA_ARGS="${SC7_EXTRA_ARGS:-}"
exec runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && ${SEISCOMP_DIR}/bin/scmaster --verbosity=4 --console=1 $SC7_EXTRA_ARGS"
