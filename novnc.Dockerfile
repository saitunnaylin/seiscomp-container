# Use the base image with SeisComP pre-installed
ARG BASE_IMAGE=seiscomp-base:latest
FROM ${BASE_IMAGE}

# Install XFCE desktop environment, VNC server, and noVNC
RUN apt-get update && apt-get install -y \
      xfce4 \
      xfce4-goodies \
      xfce4-terminal \
      dbus-x11 \
      x11vnc \
      xvfb \
      supervisor \
      net-tools \
      openssh-server \
      && rm -rf /var/lib/apt/lists/*

# Install noVNC from GitHub
RUN mkdir -p /opt/novnc && \
    cd /opt/novnc && \
    wget -qO- https://github.com/novnc/noVNC/archive/v1.4.0.tar.gz | tar xz --strip-components=1 && \
    cd /opt/novnc/utils && \
    git clone https://github.com/novnc/websockify.git websockify || \
    (cd websockify && git pull) || true && \
    # Create index.html that redirects to vnc.html for easier access
    cd /opt/novnc && \
    echo '<!DOCTYPE html><html><head><meta http-equiv="refresh" content="0;url=vnc.html"></head><body><a href="vnc.html">Click here if not redirected</a></body></html>' > index.html

# Install websockify via pip (Ubuntu 24.04 requires --break-system-packages)
# In a container environment, this is safe since we're not affecting the host system
RUN pip3 install --no-cache-dir --break-system-packages websockify

# Install Qt5 runtime libraries for SeisComP GUI applications (GUI apps use Qt5)
RUN apt-get update && apt-get install -y \
      libqt5core5a \
      libqt5gui5 \
      libqt5widgets5 \
      libqt5svg5 \
      libqt5network5 \
      libqt5xml5 \
      && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/seiscomp

# Environment variables
ENV DISPLAY=:1
ENV VNC_USER=novncuser
ENV VNC_PASS=novncpass
ENV VNC_PW=vncpassword
ENV VNC_RESOLUTION=1920x1080
ENV SC7_DB_HOST=db
ENV SC7_DB_PORT=5432
ENV SC7_DB_USER=seiscomp
ENV SC7_DB_PASS=seiscomp
ENV SC7_DB_NAME=seiscomp
ENV SC7_MESSAGING_HOST=scmaster
ENV USE_GSM=1
ENV SEISCOMP_ROOT=/opt/seiscomp

# Copy entrypoint script for SeisComP installation
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Create supervisor configuration
RUN mkdir -p /etc/supervisor/conf.d && \
    echo '[supervisord]' > /etc/supervisor/conf.d/supervisord.conf && \
    echo 'nodaemon=true' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'user=root' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '[program:xvfb]' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'command=/usr/bin/Xvfb :1 -screen 0 1920x1080x24 -ac +extension GLX +render -noreset' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'autorestart=true' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'priority=100' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startsecs=2' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startretries=3' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '[program:x11vnc]' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'command=/usr/bin/x11vnc -forever -rfbauth /root/.vnc/passwd -shared -rfbport 5900 -display :1 -noxdamage' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'autorestart=true' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'priority=200' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startsecs=3' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startretries=3' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '[program:xfce]' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'command=/bin/bash -c "export DISPLAY=:1 && startxfce4"' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'user=novncuser' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'environment=DISPLAY=":1",HOME="/home/novncuser",USER="novncuser"' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'autorestart=true' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'priority=300' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo '[program:websockify]' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'command=/usr/local/bin/websockify --web=/opt/novnc 6080 localhost:5900' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'autorestart=true' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'priority=400' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startsecs=3' >> /etc/supervisor/conf.d/supervisord.conf && \
    echo 'startretries=3' >> /etc/supervisor/conf.d/supervisord.conf

# Create startup script
RUN echo '#!/bin/bash' > /usr/local/bin/start-novnc.sh && \
    echo 'set -eo pipefail' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Install SeisComP via entrypoint script (non-blocking for GUI)' >> /usr/local/bin/start-novnc.sh && \
    echo '/usr/local/bin/entrypoint.sh &' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Create VNC user' >> /usr/local/bin/start-novnc.sh && \
    echo 'useradd -m -s /bin/bash -G sudo "${VNC_USER}" || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'echo "${VNC_USER}:${VNC_PASS}" | chpasswd' >> /usr/local/bin/start-novnc.sh && \
    echo 'echo "${VNC_USER} ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers || true' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Setup X11 and VNC password' >> /usr/local/bin/start-novnc.sh && \
    echo 'mkdir -p /home/${VNC_USER}/.vnc /home/${VNC_USER}/.config /run/dbus /var/lib/dbus /root/.vnc' >> /usr/local/bin/start-novnc.sh && \
    echo '# Create password file directly in /root/.vnc/passwd (x11vnc runs as root)' >> /usr/local/bin/start-novnc.sh && \
    echo 'x11vnc -storepasswd "${VNC_PW}" /root/.vnc/passwd || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'chmod 600 /root/.vnc/passwd 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '# Also create in user home for compatibility' >> /usr/local/bin/start-novnc.sh && \
    echo 'cp /root/.vnc/passwd /home/${VNC_USER}/.vnc/passwd 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'chmod 600 /home/${VNC_USER}/.vnc/passwd 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'chown ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/.vnc/passwd 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'chown -R ${VNC_USER}:${VNC_USER} /home/${VNC_USER}' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Wait a bit for SeisComP installation' >> /usr/local/bin/start-novnc.sh && \
    echo 'sleep 10' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Wait for SeisComP to be installed (check every 2 seconds, up to 60 seconds)' >> /usr/local/bin/start-novnc.sh && \
    echo 'SEISCOMP_READY=false' >> /usr/local/bin/start-novnc.sh && \
    echo 'for i in {1..30}; do' >> /usr/local/bin/start-novnc.sh && \
    echo '  if [[ -d /opt/seiscomp ]] && [[ -f /opt/seiscomp/bin/scrttv ]]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '    SEISCOMP_READY=true' >> /usr/local/bin/start-novnc.sh && \
    echo '    break' >> /usr/local/bin/start-novnc.sh && \
    echo '  fi' >> /usr/local/bin/start-novnc.sh && \
    echo '  sleep 2' >> /usr/local/bin/start-novnc.sh && \
    echo 'done' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Set up SeisComP environment for GUI user' >> /usr/local/bin/start-novnc.sh && \
    echo 'if [[ "$SEISCOMP_READY" == "true" ]]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '  export SEISCOMP_ROOT=/opt/seiscomp' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create maps directory to suppress map tile errors (maps are optional)' >> /usr/local/bin/start-novnc.sh && \
    echo '  mkdir -p /opt/seiscomp/share/maps 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export DISPLAY=:1" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export SEISCOMP_ROOT=/opt/seiscomp" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export PATH=\\$HOME/bin:\\$SEISCOMP_ROOT/bin:\\$PATH" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export LD_LIBRARY_PATH=\\$SEISCOMP_ROOT/lib:\\${LD_LIBRARY_PATH:-}" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export XDG_RUNTIME_DIR=/tmp/runtime-${VNC_USER}" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export XDG_SESSION_TYPE=x11" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export QT_X11_NO_MITSHM=1" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export QT_SESSION_MANAGER=" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Also set LD_LIBRARY_PATH in .profile for non-interactive shells' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export SEISCOMP_ROOT=/opt/seiscomp" >> /home/${VNC_USER}/.profile' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export PATH=\\$SEISCOMP_ROOT/bin:\\$PATH" >> /home/${VNC_USER}/.profile' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export LD_LIBRARY_PATH=\\$SEISCOMP_ROOT/lib:\\${LD_LIBRARY_PATH:-}" >> /home/${VNC_USER}/.profile' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create wrapper scripts for SeisComP GUI applications to ensure LD_LIBRARY_PATH is set' >> /usr/local/bin/start-novnc.sh && \
    echo '  mkdir -p /home/${VNC_USER}/bin' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /home/${VNC_USER}/bin/scolv <<EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '#!/bin/bash' >> /usr/local/bin/start-novnc.sh && \
    echo 'export SEISCOMP_ROOT=/opt/seiscomp' >> /usr/local/bin/start-novnc.sh && \
    echo 'export PATH=/opt/seiscomp/bin:$PATH' >> /usr/local/bin/start-novnc.sh && \
    echo 'export LD_LIBRARY_PATH=/opt/seiscomp/lib:$LD_LIBRARY_PATH' >> /usr/local/bin/start-novnc.sh && \
    echo 'export DISPLAY=:1' >> /usr/local/bin/start-novnc.sh && \
    echo 'export QT_SESSION_MANAGER=' >> /usr/local/bin/start-novnc.sh && \
    echo 'export QT_X11_NO_MITSHM=1' >> /usr/local/bin/start-novnc.sh && \
    echo 'export XDG_SESSION_TYPE=x11' >> /usr/local/bin/start-novnc.sh && \
    echo 'export XDG_RUNTIME_DIR=/tmp/runtime-${VNC_USER}' >> /usr/local/bin/start-novnc.sh && \
    echo 'exec /opt/seiscomp/bin/scolv "$@"' >> /usr/local/bin/start-novnc.sh && \
    echo 'EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod +x /home/${VNC_USER}/bin/scolv' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/bin/scolv' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create scrttv wrapper with recordStream' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /home/${VNC_USER}/bin/scrttv <<'\''SCRIPT_EOF'\''' >> /usr/local/bin/start-novnc.sh && \
    echo '#!/bin/bash' >> /usr/local/bin/start-novnc.sh && \
    echo 'export SEISCOMP_ROOT=/opt/seiscomp' >> /usr/local/bin/start-novnc.sh && \
    echo 'export PATH=/opt/seiscomp/bin:$PATH' >> /usr/local/bin/start-novnc.sh && \
    echo 'export LD_LIBRARY_PATH=/opt/seiscomp/lib:$LD_LIBRARY_PATH' >> /usr/local/bin/start-novnc.sh && \
    echo 'export DISPLAY=:1' >> /usr/local/bin/start-novnc.sh && \
    echo 'export QT_SESSION_MANAGER=' >> /usr/local/bin/start-novnc.sh && \
    echo 'export QT_X11_NO_MITSHM=1' >> /usr/local/bin/start-novnc.sh && \
    echo 'export XDG_SESSION_TYPE=x11' >> /usr/local/bin/start-novnc.sh && \
    echo 'export XDG_RUNTIME_DIR=/tmp/runtime-${VNC_USER}' >> /usr/local/bin/start-novnc.sh && \
    echo 'unset SC7_MESSAGING_HOST SC7_MESSAGING_QUEUE' >> /usr/local/bin/start-novnc.sh && \
    echo 'if [ -z "${SC7_RECORD_STREAM}" ]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '  RECORD_STREAM="slink://link.geonet.org.nz:18000"' >> /usr/local/bin/start-novnc.sh && \
    echo 'else' >> /usr/local/bin/start-novnc.sh && \
    echo '  RECORD_STREAM="$SC7_RECORD_STREAM"' >> /usr/local/bin/start-novnc.sh && \
    echo 'fi' >> /usr/local/bin/start-novnc.sh && \
    echo '# Only show wrapper messages if SC7_DEBUG is set' >> /usr/local/bin/start-novnc.sh && \
    echo 'if [ -n "${SC7_DEBUG:-}" ]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "[scrttv-wrapper] Direct SeedLink: $RECORD_STREAM" >&2' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "[scrttv-wrapper] Requesting channels: NZ.*.*.HH?" >&2' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "[scrttv-wrapper] Using --offline --no-inventory to bypass config module" >&2' >> /usr/local/bin/start-novnc.sh && \
    echo 'fi' >> /usr/local/bin/start-novnc.sh && \
    echo '# Use .orig if it exists, otherwise use direct path (avoid command substitution)' >> /usr/local/bin/start-novnc.sh && \
    echo 'if [ -f "/opt/seiscomp/bin/scrttv.orig" ] && [ ! -L "/opt/seiscomp/bin/scrttv.orig" ]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '  SCRTTV_BIN="/opt/seiscomp/bin/scrttv.orig"' >> /usr/local/bin/start-novnc.sh && \
    echo 'else' >> /usr/local/bin/start-novnc.sh && \
    echo '  SCRTTV_BIN="/opt/seiscomp/bin/scrttv"' >> /usr/local/bin/start-novnc.sh && \
    echo 'fi' >> /usr/local/bin/start-novnc.sh && \
    echo '# Build arguments array to avoid argument list too long error' >> /usr/local/bin/start-novnc.sh && \
    echo 'ARGS=("--offline" "--no-inventory" "--start-at-now" "--rt" "-I" "$RECORD_STREAM" "--channels" "NZ.*.*.HH?")' >> /usr/local/bin/start-novnc.sh && \
    echo '# Add user-provided arguments' >> /usr/local/bin/start-novnc.sh && \
    echo 'ARGS+=("$@")' >> /usr/local/bin/start-novnc.sh && \
    echo '# Launch scrttv with direct SeedLink connection' >> /usr/local/bin/start-novnc.sh && \
    echo 'exec "$SCRTTV_BIN" "${ARGS[@]}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'SCRIPT_EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod +x /home/${VNC_USER}/bin/scrttv' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/bin/scrttv' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create symlink to ensure wrapper is always used' >> /usr/local/bin/start-novnc.sh && \
    echo '  if [ -f /opt/seiscomp/bin/scrttv ]; then' >> /usr/local/bin/start-novnc.sh && \
    echo '    mv /opt/seiscomp/bin/scrttv /opt/seiscomp/bin/scrttv.orig 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '    ln -sf /home/${VNC_USER}/bin/scrttv /opt/seiscomp/bin/scrttv 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  fi' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Add user bin to PATH' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export PATH=\\$HOME/bin:\\$PATH" >> /home/${VNC_USER}/.bashrc' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "export PATH=\\$HOME/bin:\\$PATH" >> /home/${VNC_USER}/.profile' >> /usr/local/bin/start-novnc.sh && \
    echo '  mkdir -p /tmp/runtime-${VNC_USER} && chown -R ${VNC_USER}:${VNC_USER} /tmp/runtime-${VNC_USER} && chmod 700 /tmp/runtime-${VNC_USER} 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Generate GUI module config files from environment variables' >> /usr/local/bin/start-novnc.sh && \
    echo '  MESSAGING_HOST=${SC7_MESSAGING_HOST:-scmaster}' >> /usr/local/bin/start-novnc.sh && \
    echo '  MESSAGING_QUEUE=${SC7_MESSAGING_QUEUE:-production}' >> /usr/local/bin/start-novnc.sh && \
    echo '  mkdir -p /opt/seiscomp/etc/modules /home/${VNC_USER}/.seiscomp/global /home/${VNC_USER}/.seiscomp/modules' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create global.cfg to set default messaging server (overrides localhost/production default)' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Create both user-level and system-level global.cfg for maximum compatibility' >> /usr/local/bin/start-novnc.sh && \
    echo '  # User-level: ~/.seiscomp/global.cfg (not in subdirectory)' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /home/${VNC_USER}/.seiscomp/global.cfg <<EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '# SeisComP Global Configuration' >> /usr/local/bin/start-novnc.sh && \
    echo '# Default messaging server for all GUI applications' >> /usr/local/bin/start-novnc.sh && \
    echo '# This overrides the built-in default of localhost/production' >> /usr/local/bin/start-novnc.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-novnc.sh && \
    echo 'EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod 644 /home/${VNC_USER}/.seiscomp/global.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/.seiscomp/global.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  # System-level: /opt/seiscomp/etc/global/global.cfg' >> /usr/local/bin/start-novnc.sh && \
    echo '  mkdir -p /opt/seiscomp/etc/global' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /opt/seiscomp/etc/global/global.cfg <<EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '# SeisComP Global Configuration' >> /usr/local/bin/start-novnc.sh && \
    echo '# Default messaging server for all GUI applications' >> /usr/local/bin/start-novnc.sh && \
    echo '# This overrides the built-in default of localhost/production' >> /usr/local/bin/start-novnc.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-novnc.sh && \
    echo '# Stream bindings for scrttv (real-time waveforms via config module)' >> /usr/local/bin/start-novnc.sh && \
    echo '# If SC7_RECORD_STREAM is set, use it; otherwise leave unset' >> /usr/local/bin/start-novnc.sh && \
    echo 'EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Do NOT add stream binding to global.cfg - scrttv wrapper uses direct SeedLink connection' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Stream bindings in config files would override --offline mode' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod 644 /opt/seiscomp/etc/global/global.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Generate scolv.cfg' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /opt/seiscomp/etc/modules/scolv.cfg <<EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '# SeisComP scolv (GUI) Configuration' >> /usr/local/bin/start-novnc.sh && \
    echo '# Generated from environment variables' >> /usr/local/bin/start-novnc.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-novnc.sh && \
    echo 'EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Generate scrttv.cfg' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Generate unique client name using hostname and timestamp' >> /usr/local/bin/start-novnc.sh && \
    echo '  UNIQUE_CLIENT_NAME="scrttv-novnc-$(hostname)-$(date +%s)"' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Write scrttv.cfg with proper variable expansion' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /opt/seiscomp/etc/modules/scrttv.cfg <<SCRTTV_EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '# SeisComP scrttv (GUI) Configuration' >> /usr/local/bin/start-novnc.sh && \
    echo '# Generated from environment variables' >> /usr/local/bin/start-novnc.sh && \
    echo 'connection.server = ${MESSAGING_HOST}/${MESSAGING_QUEUE}' >> /usr/local/bin/start-novnc.sh && \
    echo '# Unique client name to avoid "Client name not unique" errors' >> /usr/local/bin/start-novnc.sh && \
    echo 'connection.clientname = ${UNIQUE_CLIENT_NAME}' >> /usr/local/bin/start-novnc.sh && \
    echo '# Record stream configuration (for waveform data)' >> /usr/local/bin/start-novnc.sh && \
    echo '# If SC7_RECORD_STREAM is set, use it; otherwise leave unset for database-only mode' >> /usr/local/bin/start-novnc.sh && \
    echo '# To use a SeedLink server, set: recordStream = slink://host:port' >> /usr/local/bin/start-novnc.sh && \
    echo '# To use slarchive, set: recordStream = sdsarchive://path' >> /usr/local/bin/start-novnc.sh && \
    echo '# To use file-based, set: recordStream = file://path/to/miniseed' >> /usr/local/bin/start-novnc.sh && \
    echo '# Leave unset to use database-only mode (no real-time waveforms)' >> /usr/local/bin/start-novnc.sh && \
    echo 'SCRTTV_EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Do NOT add recordStream to scrttv.cfg - wrapper uses direct SeedLink connection' >> /usr/local/bin/start-novnc.sh && \
    echo '  # recordStream in config file would override --offline mode and cause "using configured streams" message' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Update client name with actual value (replace variable with expanded value)' >> /usr/local/bin/start-novnc.sh && \
    echo '  sed -i "s|connection.clientname = \${UNIQUE_CLIENT_NAME}|connection.clientname = ${UNIQUE_CLIENT_NAME}|g" /opt/seiscomp/etc/modules/scrttv.cfg' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod 644 /opt/seiscomp/etc/modules/*.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Hybrid approach: Create database.cfg for direct database connection' >> /usr/local/bin/start-novnc.sh && \
    echo '  # scolv will use messaging (scmaster/production) for real-time data' >> /usr/local/bin/start-novnc.sh && \
    echo '  # and direct database connection for database queries' >> /usr/local/bin/start-novnc.sh && \
    echo '  DB_HOST=${SC7_DB_HOST:-db}' >> /usr/local/bin/start-novnc.sh && \
    echo '  DB_PORT=${SC7_DB_PORT:-5432}' >> /usr/local/bin/start-novnc.sh && \
    echo '  DB_USER=${SC7_DB_USER_READ:-seiscomp_ro}' >> /usr/local/bin/start-novnc.sh && \
    echo '  DB_PASS=${SC7_DB_PASS_READ:-seiscomp_ro}' >> /usr/local/bin/start-novnc.sh && \
    echo '  DB_NAME=${SC7_DB_NAME:-seiscomp}' >> /usr/local/bin/start-novnc.sh && \
    echo '  cat > /home/${VNC_USER}/.seiscomp/global/database.cfg <<EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '# SeisComP Database Configuration (Hybrid Mode)' >> /usr/local/bin/start-novnc.sh && \
    echo '# Direct database connection for database queries' >> /usr/local/bin/start-novnc.sh && \
    echo '# Real-time data comes via messaging (scmaster/production)' >> /usr/local/bin/start-novnc.sh && \
    echo 'type = "postgresql"' >> /usr/local/bin/start-novnc.sh && \
    echo 'parameters.host = "${DB_HOST}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'parameters.port = "${DB_PORT}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'parameters.database = "${DB_NAME}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'parameters.user = "${DB_USER}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'parameters.password = "${DB_PASS}"' >> /usr/local/bin/start-novnc.sh && \
    echo 'EOF' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod 644 /home/${VNC_USER}/.seiscomp/global/database.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/.seiscomp/global/database.cfg 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  echo "[novnc] Created database.cfg for hybrid mode (messaging + direct DB)"' >> /usr/local/bin/start-novnc.sh && \
    echo '  # Copy module-specific config files to user directory' >> /usr/local/bin/start-novnc.sh && \
    echo '  cp -r /opt/seiscomp/etc/modules/* /home/${VNC_USER}/.seiscomp/modules/ 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  chmod -R 644 /home/${VNC_USER}/.seiscomp/modules/* 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown -R ${VNC_USER}:${VNC_USER} /home/${VNC_USER}/.seiscomp/modules 2>/dev/null || true' >> /usr/local/bin/start-novnc.sh && \
    echo '  chown -R ${VNC_USER}:${VNC_USER} /home/${VNC_USER} || true' >> /usr/local/bin/start-novnc.sh && \
    echo 'fi' >> /usr/local/bin/start-novnc.sh && \
    echo '' >> /usr/local/bin/start-novnc.sh && \
    echo '# Start supervisor to manage X11VNC, XFCE, and websockify' >> /usr/local/bin/start-novnc.sh && \
    echo 'echo "[novnc] Starting noVNC service on port 6080..."' >> /usr/local/bin/start-novnc.sh && \
    echo 'exec /usr/bin/supervisord -c /etc/supervisor/conf.d/supervisord.conf' >> /usr/local/bin/start-novnc.sh && \
    chmod +x /usr/local/bin/start-novnc.sh

EXPOSE 6080

# Startup script
CMD ["/usr/local/bin/start-novnc.sh"]
