# Base image with SeisComP pre-installed on AlmaLinux 10
# AlmaLinux 10 (EL10) is required for native RDP support
FROM --platform=linux/amd64 almalinux:10

# Prevent interactive prompts during package installation
ENV DEBIAN_FRONTEND=noninteractive

# Fix SSL/TLS issues with AlmaLinux 10
# The SSL error is due to OpenSSL 3.x compatibility with AlmaLinux 10 mirrors
# The error occurs at the TLS handshake level, not certificate verification
# Solution: Configure dnf to use HTTP instead of HTTPS for all repositories
# We'll keep HTTP repos active for the entire build to avoid SSL issues
RUN echo '[AppStream-http]' > /etc/yum.repos.d/almalinux-http.repo && \
    echo 'name=AlmaLinux $releasever - AppStream (HTTP)' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'baseurl=http://repo.almalinux.org/almalinux/$releasever/AppStream/$basearch/os/' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'enabled=1' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'gpgcheck=1' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo '' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo '[BaseOS-http]' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'name=AlmaLinux $releasever - BaseOS (HTTP)' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'baseurl=http://repo.almalinux.org/almalinux/$releasever/BaseOS/$basearch/os/' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'enabled=1' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'gpgcheck=1' >> /etc/yum.repos.d/almalinux-http.repo && \
    echo 'gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-AlmaLinux' >> /etc/yum.repos.d/almalinux-http.repo && \
    for repo in /etc/yum.repos.d/almalinux*.repo; do \
      if [ -f "$repo" ] && [ "$(basename "$repo")" != "almalinux-http.repo" ]; then \
        sed -i 's|^enabled=1|enabled=0|g' "$repo" || true; \
        sed -i 's|^mirrorlist=|#mirrorlist=|g' "$repo" || true; \
      fi; \
    done && \
    dnf update -y --nobest --skip-broken || true && \
    dnf install -y --nobest --skip-broken \
      ca-certificates \
      openssl \
      openssl-libs \
    && dnf clean all && \
    update-ca-trust extract 2>/dev/null || true

# Update package lists and install basic dependencies
# Use --nobest to work around package conflicts
# Continue using HTTP repos (they're still active from previous step)
RUN dnf install -y --nobest --skip-broken \
      passwd \
      sudo \
      python3 \
      python3-pip \
      tar \
      gzip \
      wget \
      curl \
      which \
    && dnf clean all

# Install base dependencies for SeisComP
# Use --nobest --skip-broken to handle EL10 package compatibility
RUN dnf install -y --nobest --skip-broken \
    libxml2-devel \
    boost-devel \
    boost-filesystem \
    boost-iostreams \
    boost-thread \
    boost-program-options \
    boost-regex \
    boost-system \
    openssl \
    openssl-libs \
    ncurses \
    mariadb-devel \
    postgresql \
    postgresql-devel \
    python3 \
    python3-pip \
    python3-devel \
    python3-numpy \
    python3-cryptography \
    python3-requests \
    python3-setuptools \
    postgresql-libs \
    gcc \
    gcc-c++ \
    make \
    pkgconfig \
    tar \
    gzip \
    wget \
    curl \
    && dnf clean all \
    && pip3 install --no-cache-dir --upgrade pip setuptools wheel \
    && pip3 install --no-cache-dir \
        tqdm \
        natsort \
        humanize \
        python-gnupg \
        beautifulsoup4

WORKDIR /opt/seiscomp

# Copy installation scripts (using direct download for AlmaLinux/RHEL 10)
COPY install-seiscomp-almalinux.sh /usr/local/bin/install-seiscomp-almalinux.sh
RUN chmod +x /usr/local/bin/install-seiscomp-almalinux.sh
COPY scripts/install-seiscomp-direct.sh /usr/local/bin/scripts/install-seiscomp-direct.sh
RUN chmod +x /usr/local/bin/scripts/install-seiscomp-direct.sh

# Install SeisComP via direct download (bypasses GSM due to metadata limitations)
RUN /usr/local/bin/install-seiscomp-almalinux.sh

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
    # HTTP repos are still active, so this will use HTTP
    dnf install -y --nobest --skip-broken sudo && \
    echo "sysop ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers && \
    dnf clean all

# Set ownership of SeisComP directories to sysop user
RUN chown -R sysop:sysop /opt/seiscomp 2>/dev/null || true

# Set environment variables
ENV SEISCOMP_ROOT=/opt/seiscomp

# Default command (will be overridden by services)
CMD ["/bin/sh", "-c", "exit 0"]
