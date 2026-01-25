#!/usr/bin/env bash
set -euo pipefail

echo "[scmag] Starting scmag service"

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

# Configure scmag module
mkdir -p "$SEISCOMP_CONFIG_DIR/modules"
SCMAG_CFG="$SEISCOMP_CONFIG_DIR/modules/scmag.cfg"

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SCMAG_CFG" ]] || [[ ! -s "$SCMAG_CFG" ]]; then
  echo "[scmag] Creating scmag.cfg..."
  SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
  SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
  
  cat > "$SCMAG_CFG" <<SCMAG_EOF
# scmag configuration
# Connection to messaging server
connection.server = ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE}
SCMAG_EOF
  
  chown sysop:sysop "$SCMAG_CFG" 2>/dev/null || true
fi

# Start scmag
echo "[scmag] Starting scmag service..."
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:${PATH}"
if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
  export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
fi

SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
SC7_EXTRA_ARGS="${SC7_EXTRA_ARGS:-}"

exec runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && ${SEISCOMP_DIR}/bin/seiscomp exec scmag -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS"
