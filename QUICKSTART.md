# Quick Start Guide

Get SeisComP Container up and running quickly! This guide will have you running in just a few minutes.

## Prerequisites

You'll need:
- Docker and Docker Compose installed (check with `docker --version` and `docker compose version`)
- About 8GB+ RAM available (more is better, but this should work)
- Internet connection (for downloading packages)

## Steps

### 1. Build Base Image

```bash
./build.sh
```

**Time**: 10-30 minutes (first time only)

### 2. Start Services

```bash
docker-compose up -d
```

### 3. Access GUI

Open browser: **http://localhost:6080**

- VNC Password: `vncpassword`

### 4. Launch Applications

In the desktop terminal:

```bash
scolv    # Event locator
scrttv   # Waveform viewer
scmv     # Map view
```

## Verify Installation

```bash
# Check all services
docker-compose ps

# View logs
docker-compose logs -f scmaster
```

## Common Commands

```bash
# Start services
docker-compose up -d

# Stop services
docker-compose stop

# View logs
docker-compose logs -f <service>

# Restart service
docker-compose restart <service>

# Access container
docker-compose exec <service> bash
```

## Troubleshooting

**Services not starting?**
```bash
docker-compose logs <service-name>
```

**Can't access GUI?**
- Check port 6080 is not in use
- Verify: `docker-compose ps novnc`

**Database issues?**
```bash
docker-compose exec db pg_isready -U seiscomp
```

For detailed information, see [README.md](README.md).
