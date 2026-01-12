#!/bin/bash
# Build script to ensure base image is built first

set -e

echo "=========================================="
echo "Step 1: Building base image with SeisComP"
echo "=========================================="
docker-compose build base

echo ""
echo "=========================================="
echo "Step 2: Building all service images"
echo "=========================================="
docker-compose build

echo ""
echo "=========================================="
echo "Build complete! You can now run:"
echo "  docker-compose up -d"
echo "=========================================="

