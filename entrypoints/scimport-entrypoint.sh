#!/usr/bin/env bash
set -euo pipefail

echo "[scimport] Starting scimport service"

# Source common functions
source /usr/local/bin/entrypoint-common.sh

# Run common setup
setup_sysop_user
verify_seiscomp
setup_directories
install_dependencies
setup_environment
wait_for_db
configure_database

# Configure scimport module
mkdir -p "$SEISCOMP_CONFIG_DIR/modules"
SCIMPORT_CFG="$SEISCOMP_CONFIG_DIR/modules/scimport.cfg"

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SCIMPORT_CFG" ]] || [[ ! -s "$SCIMPORT_CFG" ]]; then
  echo "[scimport] Creating scimport.cfg..."
  SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
  SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
  
  cat > "$SCIMPORT_CFG" <<SCIMPORT_EOF
# scimport configuration
# Connection to messaging server
connection.server = ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE}
SCIMPORT_EOF
  
  chown sysop:sysop "$SCIMPORT_CFG" 2>/dev/null || true
fi

# Start scimport
echo "[scimport] Starting scimport service..."
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:${PATH}"
if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
  export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
fi

SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
SC7_EXTRA_ARGS="${SC7_EXTRA_ARGS:-}"

exec runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && ${SEISCOMP_DIR}/bin/seiscomp exec scimport -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS"
