#!/bin/bash
# Build script to ensure base image is built first

set -e

echo "=========================================="
echo "Step 1: Building base image with SeisComP"
echo "=========================================="
docker-compose build base

echo ""
echo "=========================================="
echo "Step 2: Building single service image"
echo "=========================================="
# Ensure base image exists locally before building service image
if ! docker images | grep -q "seiscomp-base.*latest"; then
  echo "WARNING: Base image not found, building it first..."
  docker-compose build base
fi
docker-compose build seiscomp-service

echo ""
echo "=========================================="
echo "Build complete! You can now run:"
echo "  docker-compose up -d"
echo "=========================================="

