#!/usr/bin/env bash
set -euo pipefail

echo "[scevent] Starting scevent service"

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

# Configure scevent module
mkdir -p "$SEISCOMP_CONFIG_DIR/modules"
SCEVENT_CFG="$SEISCOMP_CONFIG_DIR/modules/scevent.cfg"

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$SCEVENT_CFG" ]] || [[ ! -s "$SCEVENT_CFG" ]]; then
  echo "[scevent] Creating scevent.cfg..."
  SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
  SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
  
  cat > "$SCEVENT_CFG" <<SCEVENT_EOF
# scevent configuration
# Connection to messaging server
connection.server = ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE}
SCEVENT_EOF
  
  chown sysop:sysop "$SCEVENT_CFG" 2>/dev/null || true
fi

# Start scevent
echo "[scevent] Starting scevent service..."
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:${PATH}"
if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
  export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
fi

SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
SC7_EXTRA_ARGS="${SC7_EXTRA_ARGS:-}"

exec runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && ${SEISCOMP_DIR}/bin/seiscomp exec scevent -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS"
