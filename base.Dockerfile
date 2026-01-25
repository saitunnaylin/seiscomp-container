FROM --platform=linux/amd64 ubuntu:24.04

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Update package lists and install basic dependencies
RUN apt-get update && apt-get install -y \
      ca-certificates \
      passwd \
      sudo \
      openssl \
      python3 \
      python3-pip \
      python3-venv \
      tar \
      gzip \
      wget \
      curl \
    && rm -rf /var/lib/apt/lists/*

# Install base dependencies for SeisComP
RUN apt-get update && apt-get install -y \
    libxml2-dev \
    libboost-all-dev \
    libboost-filesystem-dev \
    libboost-iostreams-dev \
    libboost-thread-dev \
    libboost-program-options-dev \
    libboost-regex-dev \
    libboost-system-dev \
    openssl \
    libncurses6 \
    libmariadb-dev \
    postgresql-client \
    postgresql-server-dev-all \
    python3 \
    python3-pip \
    python3-dev \
    python3-venv \
    python3-numpy \
    python3-cryptography \
    python3-requests \
    python3-setuptools \
    libpq-dev \
    build-essential \
    pkg-config \
    tar \
    gzip \
    wget \
    curl \
    && rm -rf /var/lib/apt/lists/* \
    && pip3 install --no-cache-dir --break-system-packages --upgrade pip setuptools wheel \
    && pip3 install --no-cache-dir --break-system-packages \
        tqdm \
        natsort \
        humanize \
        python-gnupg \
        beautifulsoup4 \
    && python3 -m venv --help >/dev/null 2>&1 || echo "WARNING: venv module check failed"

WORKDIR /opt/seiscomp

# Set Python3 path for GSM
ENV PYTHON3=/usr/bin/python3
ENV PYTHON=/usr/bin/python3

# Copy GSM configuration file
COPY gsm/gsm.conf /tmp/gsm.conf

# Copy installation scripts
COPY install-seiscomp.sh /usr/local/bin/install-seiscomp.sh
RUN chmod +x /usr/local/bin/install-seiscomp.sh
COPY scripts/ /usr/local/bin/scripts/
RUN chmod +x /usr/local/bin/scripts/*.sh

# Install SeisComP via GSM (this will be done during build)
RUN /usr/local/bin/install-seiscomp.sh

# Create sysop user as per Gempa documentation
# The sysop user is the standard user for running SeisComP services
# Try with UID 1000 first, fall back to auto-assigned UID if 1000 is taken
RUN if ! id -u sysop >/dev/null 2>&1; then \
      useradd -m -s /bin/bash -u 1000 sysop 2>&1 || \
      useradd -m -s /bin/bash sysop 2>&1 || \
      (echo "ERROR: Failed to create sysop user" && exit 1); \
    fi && \
    echo "sysop user created successfully" && \
    # Configure passwordless sudo for sysop user (required for install-deps)
    apt-get update && apt-get install -y sudo && \
    echo "sysop ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers && \
    rm -rf /var/lib/apt/lists/*

# Set ownership of SeisComP directories to sysop user
RUN chown -R sysop:sysop /opt/seiscomp /opt/gsm 2>/dev/null || true

# Set environment variables
ENV SEISCOMP_ROOT=/opt/seiscomp
ENV USE_GSM=1

# Default command (will be overridden by services)
CMD ["/bin/sh", "-c", "exit 0"]

