# RDP-based GUI container for SeisComP
# Uses AlmaLinux 10 (EL10) as base OS - required for native GNOME RDP support
# Native GNOME Remote Desktop (gnome-remote-desktop) is available in EL10
ARG BASE_IMAGE=seiscomp-base-almalinux:latest
FROM ${BASE_IMAGE}

# Install GNOME desktop and native RDP server (gnome-remote-desktop)
# EL10 has native GNOME RDP support built-in via gnome-remote-desktop
# Use --nobest --skip-broken to handle EL10 package compatibility
RUN dnf update -y --nobest --skip-broken || true && \
    dnf install -y --nobest --skip-broken epel-release && \
    dnf install -y --nobest --skip-broken \
      gnome-remote-desktop \
      gnome-session \
      gnome-shell \
      gdm \
      freerdp \
      supervisor \
      net-tools \
      openssh-server \
      firewalld \
      && dnf clean all

# Install Qt5 runtime libraries for SeisComP GUI applications
RUN dnf install -y --nobest --skip-broken \
      qt5-qtbase \
      qt5-qtbase-gui \
      qt5-qtsvg \
      qt5-qtnetwork \
      qt5-qtxml \
      qt5-qtx11extras \
      && dnf clean all

WORKDIR /opt/seiscomp

# Environment variables
ENV DISPLAY=:0
ENV XDG_SESSION_TYPE=wayland
ENV XDG_SESSION_CLASS=user
ENV XDG_RUNTIME_DIR=/run/user/1000
ENV RDP_USER=rdpuser
ENV RDP_PASS=rdppass
ENV RDP_PORT=3389
ENV SC7_DB_HOST=db
ENV SC7_DB_PORT=5432
ENV SC7_DB_USER=seiscomp
ENV SC7_DB_PASS=seiscomp
ENV SC7_DB_NAME=seiscomp
ENV SC7_MESSAGING_HOST=scmaster
ENV USE_GSM=1
ENV SEISCOMP_ROOT=/opt/seiscomp

# Copy entrypoint script
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Create startup script for native GNOME RDP
RUN echo '#!/bin/bash' > /usr/local/bin/start-rdp.sh && \
    echo 'set -eo pipefail' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Install SeisComP via entrypoint script (non-blocking for GUI)' >> /usr/local/bin/start-rdp.sh && \
    echo '/usr/local/bin/entrypoint.sh &' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Create RDP user' >> /usr/local/bin/start-rdp.sh && \
    echo 'if ! id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Check if UID 1000 is available, if not use next available UID' >> /usr/local/bin/start-rdp.sh && \
    echo '  if id -u 1000 >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] UID 1000 is already taken, using next available UID"' >> /usr/local/bin/start-rdp.sh && \
    echo '    useradd -m -s /bin/bash "${RDP_USER}" || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  else' >> /usr/local/bin/start-rdp.sh && \
    echo '    useradd -m -s /bin/bash -u 1000 "${RDP_USER}" || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Set password only if user was created successfully' >> /usr/local/bin/start-rdp.sh && \
    echo '  if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "${RDP_USER}:${RDP_PASS}" | chpasswd || true' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "${RDP_USER} ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo 'else' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] User ${RDP_USER} already exists"' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Update password if user exists' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "${RDP_USER}:${RDP_PASS}" | chpasswd || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '# Ensure home directory exists' >> /usr/local/bin/start-rdp.sh && \
    echo 'if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R "${RDP_USER}:${RDP_USER}" "${RDP_HOME}" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Wait a bit for SeisComP installation' >> /usr/local/bin/start-rdp.sh && \
    echo 'sleep 10' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Set up SeisComP environment for RDP user' >> /usr/local/bin/start-rdp.sh && \
    echo 'if [[ -d /opt/seiscomp ]] && id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  export SEISCOMP_ROOT=/opt/seiscomp' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Ensure home directory and .bashrc exist' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  touch "${RDP_HOME}/.bashrc" "${RDP_HOME}/.profile" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown "${RDP_USER}:${RDP_USER}" "${RDP_HOME}/.bashrc" "${RDP_HOME}/.profile" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export DISPLAY=:0" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export SEISCOMP_ROOT=/opt/seiscomp" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export PATH=\\$SEISCOMP_ROOT/bin:\\$PATH" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export LD_LIBRARY_PATH=\\$SEISCOMP_ROOT/lib:\\${LD_LIBRARY_PATH:-}" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export XDG_RUNTIME_DIR=/run/user/${RDP_UID}" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Also set in .profile for non-interactive shells' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export SEISCOMP_ROOT=/opt/seiscomp" >> "${RDP_HOME}/.profile"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export PATH=\\$SEISCOMP_ROOT/bin:\\$PATH" >> "${RDP_HOME}/.profile"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export LD_LIBRARY_PATH=\\$SEISCOMP_ROOT/lib:\\${LD_LIBRARY_PATH:-}" >> "${RDP_HOME}/.profile"' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create wrapper scripts for SeisComP GUI applications' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}/bin" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > "${RDP_HOME}/bin/scolv" <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '#!/bin/bash' >> /usr/local/bin/start-rdp.sh && \
    echo 'export SEISCOMP_ROOT=/opt/seiscomp' >> /usr/local/bin/start-rdp.sh && \
    echo 'export PATH=/opt/seiscomp/bin:$PATH' >> /usr/local/bin/start-rdp.sh && \
    echo 'export LD_LIBRARY_PATH=/opt/seiscomp/lib:$LD_LIBRARY_PATH' >> /usr/local/bin/start-rdp.sh && \
    echo 'export DISPLAY=:0' >> /usr/local/bin/start-rdp.sh && \
    echo 'export XDG_RUNTIME_DIR=/run/user/1000' >> /usr/local/bin/start-rdp.sh && \
    echo 'exec /opt/seiscomp/bin/scolv "$@"' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod +x "${RDP_HOME}/bin/scolv" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown ${RDP_USER}:${RDP_USER} "${RDP_HOME}/bin/scolv" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Add user bin to PATH' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export PATH=\\$HOME/bin:\\$PATH" >> "${RDP_HOME}/.bashrc"' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "export PATH=\\$HOME/bin:\\$PATH" >> "${RDP_HOME}/.profile"' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /run/user/${RDP_UID} && chown -R ${RDP_USER}:${RDP_USER} /run/user/${RDP_UID} && chmod 700 /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate GUI module config files from environment variables' >> /usr/local/bin/start-rdp.sh && \
    echo '  MESSAGING_HOST=${SC7_MESSAGING_HOST:-scmaster}' >> /usr/local/bin/start-rdp.sh && \
    echo '  MESSAGING_QUEUE=${SC7_MESSAGING_QUEUE:-production}' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /opt/seiscomp/etc/modules "${RDP_HOME}/.seiscomp/global" "${RDP_HOME}/.seiscomp/modules" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create global.cfg to set default messaging server' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > "${RDP_HOME}/.seiscomp/global.cfg" <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '# SeisComP Global Configuration' >> /usr/local/bin/start-rdp.sh && \
    echo '# Default messaging server for all GUI applications' >> /usr/local/bin/start-rdp.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 644 "${RDP_HOME}/.seiscomp/global.cfg" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.seiscomp/global.cfg" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # System-level global.cfg' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /opt/seiscomp/etc/global' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > /opt/seiscomp/etc/global/global.cfg <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '# SeisComP Global Configuration' >> /usr/local/bin/start-rdp.sh && \
    echo '# Default messaging server for all GUI applications' >> /usr/local/bin/start-rdp.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 644 /opt/seiscomp/etc/global/global.cfg 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate scolv.cfg' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > /opt/seiscomp/etc/modules/scolv.cfg <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '# SeisComP scolv (GUI) Configuration' >> /usr/local/bin/start-rdp.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate scrttv.cfg' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > /opt/seiscomp/etc/modules/scrttv.cfg <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '# SeisComP scrttv (GUI) Configuration' >> /usr/local/bin/start-rdp.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-rdp.sh && \
    echo 'recordStream = ${SC7_RECORD_STREAM:-}' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 644 /opt/seiscomp/etc/modules/*.cfg 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Hybrid approach: Create database.cfg for direct database connection' >> /usr/local/bin/start-rdp.sh && \
    echo '  DB_HOST=${SC7_DB_HOST:-db}' >> /usr/local/bin/start-rdp.sh && \
    echo '  DB_PORT=${SC7_DB_PORT:-5432}' >> /usr/local/bin/start-rdp.sh && \
    echo '  DB_USER=${SC7_DB_USER_READ:-seiscomp_ro}' >> /usr/local/bin/start-rdp.sh && \
    echo '  DB_PASS=${SC7_DB_PASS_READ:-seiscomp_ro}' >> /usr/local/bin/start-rdp.sh && \
    echo '  DB_NAME=${SC7_DB_NAME:-seiscomp}' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > "${RDP_HOME}/.seiscomp/global/database.cfg" <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '# SeisComP Database Configuration (Hybrid Mode)' >> /usr/local/bin/start-rdp.sh && \
    echo '# Direct database connection for database queries' >> /usr/local/bin/start-rdp.sh && \
    echo '# Real-time data comes via messaging (scmaster/production)' >> /usr/local/bin/start-rdp.sh && \
    echo 'type = "postgresql"' >> /usr/local/bin/start-rdp.sh && \
    echo 'parameters.host = "${DB_HOST}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'parameters.port = "${DB_PORT}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'parameters.database = "${DB_NAME}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'parameters.user = "${DB_USER}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'parameters.password = "${DB_PASS}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 644 "${RDP_HOME}/.seiscomp/global/database.cfg" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.seiscomp/global/database.cfg" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Copy module-specific config files to user directory' >> /usr/local/bin/start-rdp.sh && \
    echo '  cp -r /opt/seiscomp/etc/modules/* "${RDP_HOME}/.seiscomp/modules/" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod -R 644 "${RDP_HOME}/.seiscomp/modules/"* 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.seiscomp/modules" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] Created database.cfg for hybrid mode (messaging + direct DB)"' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Configure native GNOME Remote Desktop (headless mode for single user)' >> /usr/local/bin/start-rdp.sh && \
    echo '# Reference: https://docs.redhat.com/en/documentation/red_hat_enterprise_linux/10/html/administering_rhel_by_using_the_gnome_desktop_environment/remotely-accessing-the-desktop' >> /usr/local/bin/start-rdp.sh && \
    echo 'echo "[rdp] Configuring native GNOME Remote Desktop..."' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Create directory for TLS certificate and setup runtime directories' >> /usr/local/bin/start-rdp.sh && \
    echo 'if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create runtime directory with proper permissions' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 700 /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create dconf directory' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /run/user/${RDP_UID}/dconf 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} /run/user/${RDP_UID}/dconf 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create keyring directory (for secrets service)' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /run/user/${RDP_UID}/keyring 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} /run/user/${RDP_UID}/keyring 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create certificate directory' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}/.local/share/gnome-remote-desktop" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.local" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Generate machine-id for dbus' >> /usr/local/bin/start-rdp.sh && \
    echo 'if [ ! -f /etc/machine-id ] && [ ! -f /var/lib/dbus/machine-id ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /var/lib/dbus 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  dbus-uuidgen > /etc/machine-id 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  cp /etc/machine-id /var/lib/dbus/machine-id 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Start system DBUS FIRST (required for gnome-remote-desktop-daemon)' >> /usr/local/bin/start-rdp.sh && \
    echo 'if ! pgrep -x dbus-daemon >/dev/null 2>&1 || [ ! -S /var/run/dbus/system_bus_socket ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] Starting system dbus daemon..."' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /var/run/dbus /run/dbus 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create minimal dbus config if needed' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ ! -f /etc/dbus-1/system.conf ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    mkdir -p /etc/dbus-1 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '    cat > /etc/dbus-1/system.conf <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '<?xml version="1.0"?>' >> /usr/local/bin/start-rdp.sh && \
    echo '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">' >> /usr/local/bin/start-rdp.sh && \
    echo '<busconfig>' >> /usr/local/bin/start-rdp.sh && \
    echo '  <listen>unix:path=/var/run/dbus/system_bus_socket</listen>' >> /usr/local/bin/start-rdp.sh && \
    echo '  <policy context="default">' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow send_destination="*" eavesdrop="true"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow eavesdrop="true"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow own="*"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow own_prefix="org.gnome.RemoteDesktop"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '  </policy>' >> /usr/local/bin/start-rdp.sh && \
    echo '  <policy user="${RDP_USER}">' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow own="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow send_destination="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow receive_sender="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '  </policy>' >> /usr/local/bin/start-rdp.sh && \
    echo '</busconfig>' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Start system dbus' >> /usr/local/bin/start-rdp.sh && \
    echo '  dbus-daemon --system --fork --nopidfile 2>&1 || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  sleep 2  # Wait for system dbus to start' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ -S /var/run/dbus/system_bus_socket ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] System dbus started successfully"' >> /usr/local/bin/start-rdp.sh && \
    echo '  else' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] WARNING: System dbus socket not found"' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo 'else' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] System dbus already running"' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Verify system dbus is ready (required for daemon)' >> /usr/local/bin/start-rdp.sh && \
    echo 'if [ ! -S /var/run/dbus/system_bus_socket ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] ERROR: System dbus socket not found, cannot continue"' >> /usr/local/bin/start-rdp.sh && \
    echo '  exit 1' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Start user session dbus NOW (before daemon, after system dbus)' >> /usr/local/bin/start-rdp.sh && \
    echo 'if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 700 /run/user/${RDP_UID} 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create session dbus config to allow RemoteDesktop service name' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}/.config/dbus-1" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > "${RDP_HOME}/.config/dbus-1/session.conf" <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">' >> /usr/local/bin/start-rdp.sh && \
    echo '<busconfig>' >> /usr/local/bin/start-rdp.sh && \
    echo '  <policy context="default">' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow own="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow send_destination="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '    <allow receive_sender="org.gnome.RemoteDesktop.Headless"/>' >> /usr/local/bin/start-rdp.sh && \
    echo '  </policy>' >> /usr/local/bin/start-rdp.sh && \
    echo '</busconfig>' >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.config" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Kill any stale processes before starting fresh' >> /usr/local/bin/start-rdp.sh && \
    echo '  pkill -9 -u ${RDP_USER} gnome-remote-desktop-daemon 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  pkill -9 -u ${RDP_USER} dbus-daemon 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  sleep 2  # Wait for processes to fully terminate and release service names' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Start user session dbus' >> /usr/local/bin/start-rdp.sh && \
    echo '  if ! pgrep -u ${RDP_USER} dbus-daemon >/dev/null 2>&1 || [ ! -S /run/user/${RDP_UID}/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] Starting user session dbus..."' >> /usr/local/bin/start-rdp.sh && \
    echo '    runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/${RDP_UID} && dbus-daemon --session --fork --address=unix:path=/run/user/${RDP_UID}/bus --nofork --nopidfile 2>&1" &' >> /usr/local/bin/start-rdp.sh && \
    echo '    sleep 3  # Wait for dbus to start and create socket' >> /usr/local/bin/start-rdp.sh && \
    echo '    # Verify dbus is running' >> /usr/local/bin/start-rdp.sh && \
    echo '    if [ -S /run/user/${RDP_UID}/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] User session dbus is running"' >> /usr/local/bin/start-rdp.sh && \
    echo '    else' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] ERROR: User session dbus socket not found, cannot continue"' >> /usr/local/bin/start-rdp.sh && \
    echo '      exit 1' >> /usr/local/bin/start-rdp.sh && \
    echo '    fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  else' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] User session dbus already running"' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Generate self-signed TLS certificate for RDP service' >> /usr/local/bin/start-rdp.sh && \
    echo '# Run as RDP user with proper environment' >> /usr/local/bin/start-rdp.sh && \
    echo 'if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate certificate using openssl (more reliable than winpr-makecert in containers)' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] Generating TLS certificate using openssl..."' >> /usr/local/bin/start-rdp.sh && \
    echo '  mkdir -p "${RDP_HOME}/.local/share/gnome-remote-desktop" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate private key (PEM format)' >> /usr/local/bin/start-rdp.sh && \
    echo '  openssl genrsa -out "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key" 2048 2>&1' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate certificate signing request' >> /usr/local/bin/start-rdp.sh && \
    echo '  openssl req -new -key "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key" -out "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.csr" -subj "/CN=$(hostname)/O=SeisComP/C=US" 2>&1' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Generate self-signed certificate (X.509 format)' >> /usr/local/bin/start-rdp.sh && \
    echo '  openssl x509 -req -days 365 -in "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.csr" -signkey "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key" -out "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt" 2>&1' >> /usr/local/bin/start-rdp.sh && \
    echo '  rm -f "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.csr" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 600 "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 644 "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.local/share/gnome-remote-desktop" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Verify certificate is valid' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ -f "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt" ] && openssl x509 -in "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt" -noout -text >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] Certificate generated and verified successfully"' >> /usr/local/bin/start-rdp.sh && \
    echo '  else' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] WARNING: Certificate generation or verification failed"' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Configure GNOME Remote Desktop using grdctl (headless mode)' >> /usr/local/bin/start-rdp.sh && \
    echo 'if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '  RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Set environment variables for grdctl' >> /usr/local/bin/start-rdp.sh && \
    echo '  export XDG_RUNTIME_DIR=/run/user/${RDP_UID}' >> /usr/local/bin/start-rdp.sh && \
    echo '  export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/${RDP_UID}/bus' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Wait for dbus to be ready before using grdctl' >> /usr/local/bin/start-rdp.sh && \
    echo '  sleep 2  # Wait for dbus socket to be created' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Verify dbus is accessible' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ ! -S /run/user/${RDP_UID}/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] WARNING: DBUS socket not found, retrying dbus start..."' >> /usr/local/bin/start-rdp.sh && \
    echo '    runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/${RDP_UID} && dbus-daemon --session --fork --address=unix:path=/run/user/${RDP_UID}/bus --nofork --nopidfile 2>&1" &' >> /usr/local/bin/start-rdp.sh && \
    echo '    sleep 2' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Set TLS key and certificate (only if certificate exists and is valid)' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ -f "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key" ] && [ -f "${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt" ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] Setting TLS certificate..."' >> /usr/local/bin/start-rdp.sh && \
    echo '    # Set certificate using absolute paths' >> /usr/local/bin/start-rdp.sh && \
    echo '    CERT_KEY="${RDP_HOME}/.local/share/gnome-remote-desktop/tls.key"' >> /usr/local/bin/start-rdp.sh && \
    echo '    CERT_CRT="${RDP_HOME}/.local/share/gnome-remote-desktop/tls.crt"' >> /usr/local/bin/start-rdp.sh && \
    echo '    # Get actual UID and verify dbus socket exists before using grdctl' >> /usr/local/bin/start-rdp.sh && \
    echo '    ACTUAL_UID=$(getent passwd ${RDP_USER} | cut -d: -f3)' >> /usr/local/bin/start-rdp.sh && \
    echo '    if [ -z "$ACTUAL_UID" ]; then ACTUAL_UID=${RDP_UID}; fi' >> /usr/local/bin/start-rdp.sh && \
    echo '    if [ -S /run/user/$ACTUAL_UID/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Setting TLS key..."' >> /usr/local/bin/start-rdp.sh && \
    echo '      runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && grdctl --headless rdp set-tls-key \"${CERT_KEY}\" 2>&1" || echo "[rdp] WARNING: Failed to set TLS key"' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Setting TLS certificate..."' >> /usr/local/bin/start-rdp.sh && \
    echo '      runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && grdctl --headless rdp set-tls-cert \"${CERT_CRT}\" 2>&1" || echo "[rdp] WARNING: Failed to set TLS cert"' >> /usr/local/bin/start-rdp.sh && \
    echo '    else' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] WARNING: DBUS socket not available, skipping certificate setup"' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Certificate files are ready at: ${CERT_KEY} and ${CERT_CRT}"' >> /usr/local/bin/start-rdp.sh && \
    echo '    fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  else' >> /usr/local/bin/start-rdp.sh && \
    echo '    echo "[rdp] WARNING: TLS certificate not found, RDP may not work properly"' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Set credentials manually (grdctl set-credentials segfaults in containers)' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] Setting RDP credentials manually..."' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Create credentials file manually' >> /usr/local/bin/start-rdp.sh && \
    echo '  CRED_FILE="${RDP_HOME}/.local/share/gnome-remote-desktop/credentials.ini"' >> /usr/local/bin/start-rdp.sh && \
    echo '  cat > "$CRED_FILE" <<EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '[rdp]' >> /usr/local/bin/start-rdp.sh && \
    echo "username=${RDP_USER}" >> /usr/local/bin/start-rdp.sh && \
    echo "password=${RDP_PASS}" >> /usr/local/bin/start-rdp.sh && \
    echo 'EOF' >> /usr/local/bin/start-rdp.sh && \
    echo '  chmod 600 "$CRED_FILE" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  chown ${RDP_USER}:${RDP_USER} "$CRED_FILE" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] Credentials file created at $CRED_FILE"' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Enable RDP (with system dbus address)' >> /usr/local/bin/start-rdp.sh && \
    echo '  ACTUAL_UID=$(getent passwd ${RDP_USER} | cut -d: -f3)' >> /usr/local/bin/start-rdp.sh && \
    echo '  if [ -z "$ACTUAL_UID" ]; then ACTUAL_UID=${RDP_UID}; fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/var/run/dbus/system_bus_socket && grdctl --headless rdp enable 2>&1" || echo "[rdp] WARNING: Failed to enable RDP"' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Enable headless GNOME Remote Desktop service (user-level)' >> /usr/local/bin/start-rdp.sh && \
    echo '# Note: In containers, systemd services may not work - try manual start if systemctl fails' >> /usr/local/bin/start-rdp.sh && \
    echo 'if command -v systemctl >/dev/null 2>&1 && systemctl is-system-running >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '  runuser -u ${RDP_USER} -- bash -c "systemctl --user enable --now gnome-remote-desktop-headless.service 2>&1 || echo \"[rdp] WARNING: systemctl failed, trying manual start\""' >> /usr/local/bin/start-rdp.sh && \
    echo '  systemctl enable --now gnome-headless-session@${RDP_USER}.service 2>&1 || echo "[rdp] WARNING: Failed to enable headless session"' >> /usr/local/bin/start-rdp.sh && \
    echo '  systemctl set-default graphical.target 2>&1 || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'else' >> /usr/local/bin/start-rdp.sh && \
    echo '  echo "[rdp] systemd not available in container, starting GNOME Remote Desktop manually..."' >> /usr/local/bin/start-rdp.sh && \
    echo '  # Start GNOME Remote Desktop manually (without systemd)' >> /usr/local/bin/start-rdp.sh && \
    echo '  if id -u "${RDP_USER}" >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
    echo '    RDP_UID=$(id -u "${RDP_USER}")' >> /usr/local/bin/start-rdp.sh && \
    echo '    RDP_HOME=$(getent passwd "${RDP_USER}" | cut -d: -f6)' >> /usr/local/bin/start-rdp.sh && \
    echo '    # Find gnome-remote-desktop daemon binary' >> /usr/local/bin/start-rdp.sh && \
    echo '    # On AlmaLinux/RHEL, the daemon is at /usr/libexec/gnome-remote-desktop-daemon' >> /usr/local/bin/start-rdp.sh && \
    echo '    GRD_BIN=""' >> /usr/local/bin/start-rdp.sh && \
    echo '    for path in /usr/libexec/gnome-remote-desktop-daemon /usr/libexec/gnome-remote-desktop /usr/bin/gnome-remote-desktop; do' >> /usr/local/bin/start-rdp.sh && \
    echo '      if [ -f "$path" ] && [ -x "$path" ] && ! echo "$path" | grep -qE "enable-service|configuration"; then' >> /usr/local/bin/start-rdp.sh && \
    echo '        GRD_BIN="$path"' >> /usr/local/bin/start-rdp.sh && \
    echo '        break' >> /usr/local/bin/start-rdp.sh && \
    echo '      fi' >> /usr/local/bin/start-rdp.sh && \
    echo '    done' >> /usr/local/bin/start-rdp.sh && \
    echo '    if [ -n "$GRD_BIN" ] && [ -f "$GRD_BIN" ]; then' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Starting GNOME Remote Desktop daemon: $GRD_BIN"' >> /usr/local/bin/start-rdp.sh && \
    echo '      # Get actual UID for daemon' >> /usr/local/bin/start-rdp.sh && \
    echo '      ACTUAL_UID=$(getent passwd ${RDP_USER} | cut -d: -f3)' >> /usr/local/bin/start-rdp.sh && \
    echo '      if [ -z "$ACTUAL_UID" ]; then ACTUAL_UID=${RDP_UID}; fi' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Starting daemon with UID: $ACTUAL_UID"' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Verify BOTH system and session dbus are ready before starting daemon' >> /usr/local/bin/start-rdp.sh && \
      echo '      if [ ! -S /var/run/dbus/system_bus_socket ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] ERROR: System dbus not ready, cannot start daemon"' >> /usr/local/bin/start-rdp.sh && \
      echo '        exit 1' >> /usr/local/bin/start-rdp.sh && \
      echo '      fi' >> /usr/local/bin/start-rdp.sh && \
      echo '      if [ ! -S /run/user/$ACTUAL_UID/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] ERROR: Session dbus not ready, cannot start daemon"' >> /usr/local/bin/start-rdp.sh && \
      echo '        exit 1' >> /usr/local/bin/start-rdp.sh && \
      echo '      fi' >> /usr/local/bin/start-rdp.sh && \
      echo '      echo "[rdp] Both system and session dbus are ready"' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Start daemon with proper environment (both dbus are ready)' >> /usr/local/bin/start-rdp.sh && \
      echo '      echo "[rdp] Starting GNOME Remote Desktop daemon (--headless mode)..."' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Create config directory if needed' >> /usr/local/bin/start-rdp.sh && \
      echo '      mkdir -p "${RDP_HOME}/.config/gnome-remote-desktop" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '      chown -R ${RDP_USER}:${RDP_USER} "${RDP_HOME}/.config" 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Kill process holding service name if registered' >> /usr/local/bin/start-rdp.sh && \
      echo '      SERVICE_PID=$(runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetConnectionUnixProcessID string:org.gnome.RemoteDesktop.Headless 2>&1 | grep -oP '\''uint32 \\K[0-9]+'\''" 2>/dev/null || echo "")' >> /usr/local/bin/start-rdp.sh && \
      echo '      if [ -n "$SERVICE_PID" ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] Killing process $SERVICE_PID holding service name"' >> /usr/local/bin/start-rdp.sh && \
      echo '        kill -9 $SERVICE_PID 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '        sleep 2' >> /usr/local/bin/start-rdp.sh && \
      echo '      fi' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Kill ALL gnome-remote-desktop-daemon processes (not just for this user)' >> /usr/local/bin/start-rdp.sh && \
      echo '      pkill -9 gnome-remote-desktop-daemon 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '      pkill -9 -u ${RDP_USER} gnome-remote-desktop-daemon 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '      sleep 3' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Restart session dbus to release any registered service names' >> /usr/local/bin/start-rdp.sh && \
      echo '      pkill -9 -u ${RDP_USER} dbus-daemon 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '      rm -f /run/user/$ACTUAL_UID/bus 2>/dev/null || true  # Remove stale socket' >> /usr/local/bin/start-rdp.sh && \
      echo '      sleep 8  # Wait for dbus to fully terminate and release names' >> /usr/local/bin/start-rdp.sh && \
      echo '      runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && dbus-daemon --session --fork --address=unix:path=/run/user/$ACTUAL_UID/bus --nofork --nopidfile 2>&1" &' >> /usr/local/bin/start-rdp.sh && \
      echo '      sleep 6  # Wait for dbus to restart and be ready' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Verify dbus is running' >> /usr/local/bin/start-rdp.sh && \
      echo '      if [ ! -S /run/user/$ACTUAL_UID/bus ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] ERROR: Session dbus failed to restart"' >> /usr/local/bin/start-rdp.sh && \
      echo '        exit 1' >> /usr/local/bin/start-rdp.sh && \
      echo '      fi' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Verify service name is not registered and kill process if needed (retry up to 3 times)' >> /usr/local/bin/start-rdp.sh && \
      echo '      for i in 1 2 3; do' >> /usr/local/bin/start-rdp.sh && \
      echo '        SERVICE_REGISTERED=$(runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>&1 | grep -q org.gnome.RemoteDesktop.Headless && echo yes || echo no" 2>/dev/null || echo no)"' >> /usr/local/bin/start-rdp.sh && \
      echo '        if [ "$SERVICE_REGISTERED" = "no" ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '          break' >> /usr/local/bin/start-rdp.sh && \
      echo '        fi' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] Service name still registered, killing process holding it (attempt $i/3)..."' >> /usr/local/bin/start-rdp.sh && \
      echo '        SERVICE_PID=$(runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.GetConnectionUnixProcessID string:org.gnome.RemoteDesktop.Headless 2>&1 | grep -oP '\''uint32 \\K[0-9]+'\''" 2>/dev/null || echo "")' >> /usr/local/bin/start-rdp.sh && \
      echo '        if [ -n "$SERVICE_PID" ]; then' >> /usr/local/bin/start-rdp.sh && \
      echo '          kill -9 $SERVICE_PID 2>/dev/null || true' >> /usr/local/bin/start-rdp.sh && \
      echo '          sleep 2' >> /usr/local/bin/start-rdp.sh && \
      echo '        fi' >> /usr/local/bin/start-rdp.sh && \
      echo '        sleep 3' >> /usr/local/bin/start-rdp.sh && \
      echo '      done' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Start daemon with --headless flag and system dbus address' >> /usr/local/bin/start-rdp.sh && \
      echo '      echo "[rdp] Starting daemon in background..."' >> /usr/local/bin/start-rdp.sh && \
      echo '      runuser -u ${RDP_USER} -- bash -c "export XDG_RUNTIME_DIR=/run/user/$ACTUAL_UID && export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ACTUAL_UID/bus && export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/var/run/dbus/system_bus_socket && cd \"${RDP_HOME}\" && nohup $GRD_BIN --headless > /tmp/gnome-remote-desktop.log 2>&1 &" 2>&1' >> /usr/local/bin/start-rdp.sh && \
      echo '      sleep 8  # Wait longer for daemon to start and register' >> /usr/local/bin/start-rdp.sh && \
      echo '      # Check if daemon is running' >> /usr/local/bin/start-rdp.sh && \
      echo '      if command -v pgrep >/dev/null 2>&1 && pgrep -u ${RDP_USER} gnome-remote-desktop-daemon >/dev/null 2>&1; then' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] Daemon is running (PID: $(pgrep -u ${RDP_USER} gnome-remote-desktop-daemon))"' >> /usr/local/bin/start-rdp.sh && \
      echo '      else' >> /usr/local/bin/start-rdp.sh && \
      echo '        echo "[rdp] WARNING: Daemon may have exited, check logs:"' >> /usr/local/bin/start-rdp.sh && \
      echo '        tail -10 /tmp/gnome-remote-desktop.log 2>/dev/null || echo "  Log file not found"' >> /usr/local/bin/start-rdp.sh && \
      echo '      fi' >> /usr/local/bin/start-rdp.sh && \
    echo '      sleep 3  # Wait for service to start' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] GNOME Remote Desktop daemon started (check /tmp/gnome-remote-desktop.log for details)"' >> /usr/local/bin/start-rdp.sh && \
    echo '    else' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] WARNING: gnome-remote-desktop daemon binary not found"' >> /usr/local/bin/start-rdp.sh && \
    echo '      echo "[rdp] Trying to find installed files..."' >> /usr/local/bin/start-rdp.sh && \
    echo '      rpm -ql gnome-remote-desktop 2>/dev/null | grep -E "bin|libexec" | head -5 || echo "[rdp] Package not found or rpm not available"' >> /usr/local/bin/start-rdp.sh && \
    echo '    fi' >> /usr/local/bin/start-rdp.sh && \
    echo '  fi' >> /usr/local/bin/start-rdp.sh && \
    echo 'fi' >> /usr/local/bin/start-rdp.sh && \
    echo '' >> /usr/local/bin/start-rdp.sh && \
    echo '# Keep container running and show status' >> /usr/local/bin/start-rdp.sh && \
    echo 'echo "[rdp] Native GNOME Remote Desktop is ready on port ${RDP_PORT}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'echo "[rdp] Connect using RDP client to: $(hostname -I | awk '\''{print $1}'\''):${RDP_PORT}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'echo "[rdp] Username: ${RDP_USER}, Password: ${RDP_PASS}"' >> /usr/local/bin/start-rdp.sh && \
    echo 'echo "[rdp] Checking service status..."' >> /usr/local/bin/start-rdp.sh && \
    echo 'systemctl status gnome-headless-session@${RDP_USER}.service 2>&1 | head -20 || true' >> /usr/local/bin/start-rdp.sh && \
    echo 'tail -f /var/log/messages /var/log/gnome-remote-desktop.log 2>/dev/null || sleep infinity' >> /usr/local/bin/start-rdp.sh && \
    chmod +x /usr/local/bin/start-rdp.sh

# Expose RDP port
EXPOSE 3389

# Start native GNOME RDP server
CMD ["/usr/local/bin/start-rdp.sh"]
