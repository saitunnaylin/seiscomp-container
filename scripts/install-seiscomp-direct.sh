#!/usr/bin/env bash
# Direct installation of SeisComP from tar.gz file (bypasses GSM)
# This script downloads SeisComP directly from Gempa's repository
# Used for AlmaLinux/RHEL 10 where GSM metadata reports "not supported" but packages exist

set -e

echo "[direct-install] =========================================="
echo "[direct-install] Installing SeisComP directly from tar.gz"
echo "[direct-install] =========================================="

SEISCOMP_DIR="${SEISCOMP_DIR:-/opt/seiscomp}"
SEISCOMP_RELEASE="${SEISCOMP_RELEASE:-7}"
SEISCOMP_OS="rhel"
SEISCOMP_OS_VERSION="10"
SEISCOMP_ARCH="x86_64"

# Base URL for SeisComP packages
BASE_URL="https://data.gempa.de/packages/Public/seiscomp/${SEISCOMP_RELEASE}/${SEISCOMP_OS}/${SEISCOMP_OS_VERSION}/${SEISCOMP_ARCH}"

# Try to get the latest version (7.0.3 as of 2026-01-06)
# We'll try versions in reverse order (newest first)
SEISCOMP_VERSIONS=("7.0.3" "7.0.2" "7.0.1")

echo "[direct-install] Attempting to download SeisComP from: $BASE_URL"

DOWNLOAD_SUCCESS=false
DOWNLOADED_FILE=""

for version in "${SEISCOMP_VERSIONS[@]}"; do
  PACKAGE_NAME="seiscomp-${version}-${SEISCOMP_OS}-${SEISCOMP_OS_VERSION}-${SEISCOMP_ARCH}.tar.gz"
  DOWNLOAD_URL="${BASE_URL}/${PACKAGE_NAME}"
  DOWNLOAD_FILE="/tmp/${PACKAGE_NAME}"
  
  echo "[direct-install] Trying version ${version}..."
  echo "[direct-install] Download URL: $DOWNLOAD_URL"
  
  if wget -q --spider "$DOWNLOAD_URL" 2>/dev/null; then
    echo "[direct-install] Package found! Downloading ${PACKAGE_NAME}..."
    if wget -q "$DOWNLOAD_URL" -O "$DOWNLOAD_FILE"; then
      if [[ -f "$DOWNLOAD_FILE" ]] && [[ -s "$DOWNLOAD_FILE" ]]; then
        echo "[direct-install] ✅ Successfully downloaded ${PACKAGE_NAME}"
        DOWNLOAD_SUCCESS=true
        DOWNLOADED_FILE="$DOWNLOAD_FILE"
        break
      else
        echo "[direct-install] WARNING: Downloaded file is empty or missing"
        rm -f "$DOWNLOAD_FILE" 2>/dev/null || true
      fi
    else
      echo "[direct-install] WARNING: Download failed for ${version}"
      rm -f "$DOWNLOAD_FILE" 2>/dev/null || true
    fi
  else
    echo "[direct-install] Version ${version} not available"
  fi
done

if [[ "$DOWNLOAD_SUCCESS" != "true" ]] || [[ -z "$DOWNLOADED_FILE" ]] || [[ ! -f "$DOWNLOADED_FILE" ]]; then
  echo "[direct-install] ERROR: Failed to download SeisComP package from any version"
  echo "[direct-install] Tried versions: ${SEISCOMP_VERSIONS[*]}"
  echo "[direct-install] Base URL: $BASE_URL"
  exit 1
fi

# Extract the package
echo "[direct-install] Extracting SeisComP package..."
if [[ ! -d "$SEISCOMP_DIR" ]]; then
  mkdir -p "$SEISCOMP_DIR"
fi

# Extract to a temporary directory first
EXTRACT_DIR="/tmp/seiscomp-extract"
rm -rf "$EXTRACT_DIR" 2>/dev/null || true
mkdir -p "$EXTRACT_DIR"

echo "[direct-install] Extracting ${DOWNLOADED_FILE}..."
if tar -xzf "$DOWNLOADED_FILE" -C "$EXTRACT_DIR"; then
  echo "[direct-install] ✅ Package extracted successfully"
else
  echo "[direct-install] ERROR: Failed to extract package"
  rm -rf "$EXTRACT_DIR" "$DOWNLOADED_FILE" 2>/dev/null || true
  exit 1
fi

# Find the seiscomp directory in the extracted files
# The tar.gz may contain a 'seiscomp' directory or files directly
if [[ -d "$EXTRACT_DIR/seiscomp" ]]; then
  echo "[direct-install] Found seiscomp directory in extracted package"
  echo "[direct-install] Moving contents to $SEISCOMP_DIR..."
  # Move all contents from extracted/seiscomp to /opt/seiscomp
  if [[ -n "$(ls -A "$EXTRACT_DIR/seiscomp" 2>/dev/null)" ]]; then
    cp -r "$EXTRACT_DIR/seiscomp"/* "$SEISCOMP_DIR/" 2>/dev/null || {
      echo "[direct-install] WARNING: Some files may have failed to copy, trying move instead..."
      mv "$EXTRACT_DIR/seiscomp"/* "$SEISCOMP_DIR/" 2>/dev/null || true
    }
  fi
elif [[ -d "$EXTRACT_DIR/bin" ]] && [[ -d "$EXTRACT_DIR/lib" ]]; then
  # Files are directly in extract dir (already in seiscomp structure)
  echo "[direct-install] Files are in SeisComP structure"
  echo "[direct-install] Moving contents to $SEISCOMP_DIR..."
  cp -r "$EXTRACT_DIR"/* "$SEISCOMP_DIR/" 2>/dev/null || {
    echo "[direct-install] WARNING: Some files may have failed to copy, trying move instead..."
    mv "$EXTRACT_DIR"/* "$SEISCOMP_DIR/" 2>/dev/null || true
  }
else
  echo "[direct-install] ERROR: Unexpected package structure in extracted files"
  echo "[direct-install] Contents of extract directory:"
  ls -la "$EXTRACT_DIR" 2>&1 || true
  rm -rf "$EXTRACT_DIR" "$DOWNLOADED_FILE" 2>/dev/null || true
  exit 1
fi

# Clean up
rm -rf "$EXTRACT_DIR" "$DOWNLOADED_FILE" 2>/dev/null || true

# Verify installation
echo "[direct-install] Verifying installation..."
if [[ -d "$SEISCOMP_DIR" ]] && [[ -x "$SEISCOMP_DIR/bin/seiscomp" ]] || [[ -f "$SEISCOMP_DIR/bin/seiscomp" ]]; then
  echo "[direct-install] ✅ SeisComP installed successfully at $SEISCOMP_DIR"
  echo "[direct-install] SeisComP binary: $SEISCOMP_DIR/bin/seiscomp"
else
  echo "[direct-install] ERROR: SeisComP binary not found after installation"
  echo "[direct-install] Checking $SEISCOMP_DIR:"
  ls -la "$SEISCOMP_DIR" 2>&1 | head -20 || true
  if [[ -d "$SEISCOMP_DIR/bin" ]]; then
    ls -la "$SEISCOMP_DIR/bin" 2>&1 | head -10 || true
  fi
  exit 1
fi

echo "[direct-install] =========================================="
echo "[direct-install] ✅ Direct installation complete!"
echo "[direct-install] =========================================="
