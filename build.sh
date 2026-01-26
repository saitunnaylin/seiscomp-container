#!/bin/bash
# Build script to ensure base image is built first, then all module services

set -e

echo "=========================================="
echo "Step 1: Building base image with SeisComP"
echo "=========================================="
docker-compose build base

echo ""
echo "=========================================="
echo "Step 2: Building SeisComP module services"
echo "=========================================="
# Ensure base image exists locally before building service images
if ! docker images | grep -q "seiscomp-base.*latest"; then
  echo "WARNING: Base image not found, building it first..."
  docker-compose build base
fi

# Build all SeisComP module services in parallel
# Services: scmaster, scautopick, scevent, scwfparam, scmag, scamp, scdb, scimport
echo "Building all SeisComP module services..."
docker-compose build scmaster scautopick scevent scwfparam scmag scamp scdb scimport novnc

echo ""
echo "=========================================="
echo "Build complete! You can now run:"
echo "  docker-compose up -d"
echo ""
echo "Or build specific services:"
echo "  docker-compose build scmaster"
echo "=========================================="

