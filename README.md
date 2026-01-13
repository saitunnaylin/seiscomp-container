# SeisComP Container Deployment

A production-ready Docker Compose setup for deploying SeisComP 7 as containerized microservices with PostgreSQL database and web-based GUI access.

**Repository**: [https://github.com/saitunnaylin/seiscomp-container](https://github.com/saitunnaylin/seiscomp-container)

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Installation](#installation)
- [Configuration](#configuration)
- [Usage](#usage)
- [Services](#services)
- [Troubleshooting](#troubleshooting)
- [Maintenance](#maintenance)
- [Security](#security)
- [References](#references)

## Overview

This repository provides a complete containerized deployment of SeisComP (Seismological Software for Data Acquisition, Processing, Distribution, and Analysis) using Docker Compose. The setup includes:

- **Microservices Architecture**: Each SeisComP module runs in its own container
- **PostgreSQL Database**: Centralized data storage with read/write user separation
- **Web-based GUI**: Access SeisComP GUI applications via web browser using noVNC
- **Automated Setup**: GSM (Gempa SeisComP Manager) automatically installs and configures SeisComP
- **Production Ready**: Health checks, restart policies, and proper service dependencies

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                    Docker Network                            │
│                                                               │
│  ┌──────────┐         ┌──────────┐                          │
│  │   db     │◄────────┤ scmaster │                          │
│  │(Postgres)│         │ Messaging│                          │
│  └──────────┘         └─────┬────┘                          │
│                              │                                │
│         ┌────────────────────┼────────────────────┐         │
│         │                    │                    │         │
│    ┌────▼────┐         ┌─────▼─────┐      ┌──────▼─────┐  │
│    │scautopick│         │  scevent  │      │  scwfparam  │  │
│    └─────────┘         └───────────┘      └─────────────┘  │
│                                                               │
│    ┌─────────┐         ┌─────────┐      ┌──────────┐       │
│    │  scmag  │         │  scamp  │      │   scdb   │       │
│    └─────────┘         └─────────┘      └──────────┘       │
│                                                               │
│    ┌──────────┐         ┌──────────┐                        │
│    │ scimport │         │   novnc  │                        │
│    └──────────┘         │  (GUI)   │                        │
│                         └──────────┘                        │
└─────────────────────────────────────────────────────────────┘
```

### Service Dependencies

```
base (Base Image)
  └── All services depend on base image

db (PostgreSQL)
  └── scmaster (depends on: base, db)
       ├── scautopick (depends on: base, scmaster)
       ├── scevent (depends on: base, scmaster)
       ├── scwfparam (depends on: base, scmaster)
       ├── scmag (depends on: base, scmaster)
       ├── scamp (depends on: base, scmaster)
       ├── scdb (depends on: base, scmaster)
       └── scimport (depends on: base, scmaster)
       
novnc (GUI) - depends on: base, db, scmaster
  (connects to both scmaster for messaging and db for direct database access)
```

**Dependency Details:**

| Service | Dependencies | Why |
|---------|-------------|-----|
| `base` | None | Base image with SeisComP pre-installed |
| `db` | None | PostgreSQL database (foundation service) |
| `scmaster` | `base`, `db` | Needs base image and database to initialize schema |
| Processing services | `base`, `scmaster` | Need base image and scmaster messaging |
| `novnc` | `base`, `db`, `scmaster` | Needs base image, database for direct access, and scmaster for messaging |

## Deployment Options

- **Local Development**: Use `docker-compose.yml` (see [Quick Start](#quick-start))
- **Production (AWS Fargate)**: See [DEPLOYMENT_AWS_FARGATE.md](DEPLOYMENT_AWS_FARGATE.md) for AWS Fargate deployment with EFS
- **Production (Generic)**: See [DEPLOYMENT.md](DEPLOYMENT.md) for general production deployment

## Prerequisites

### System Requirements

You'll need a system with:
- **Docker Engine**: 20.10 or later (any recent version should work)
- **Docker Compose**: 2.0 or later
- **RAM**: 8GB minimum, but 16GB+ is recommended for smoother operation
- **Disk Space**: About 20GB free (for database, packages, and data)
- **Network**: Internet connection for the initial GSM package downloads (one-time setup)
- **Platform**: Linux/amd64 (tested on Ubuntu 24.04, but other Linux distributions should work too)

### Software Requirements

- Docker and Docker Compose installed and running
- Git (for cloning the repository)
- Some familiarity with Docker and SeisComP is helpful, but not strictly necessary - we'll guide you through it!

## Quick Start

```bash
# 1. Clone the repository
git clone git@github.com:saitunnaylin/seiscomp-container.git
cd seiscomp-container

# 2. Build the base image (this takes a few minutes the first time)
./build.sh

# 3. Start all services
docker-compose up -d

# 4. Check service status
docker-compose ps

# 5. Access GUI via web browser
# Open: http://localhost:6080
# VNC Password: vncpassword
```

## Installation

### Step 1: Build Base Image

The base image contains SeisComP pre-installed via GSM. We recommend building this first:

```bash
# Option 1: Use build script (recommended)
./build.sh

# Option 2: Manual build
docker-compose build base
docker-compose build
```

**Note**: The base image build takes 10-30 minutes depending on internet speed, as it downloads and installs SeisComP packages. Subsequent builds are faster due to Docker layer caching.

### Step 2: Configure Environment (Optional)

Create a `.env` file in the project root to customize settings:

```bash
# Database Configuration
SC7_DB_HOST=db
SC7_DB_PORT=5432
SC7_DB_NAME=seiscomp
SC7_DB_USER_READ=seiscomp_ro
SC7_DB_PASS_READ=seiscomp_ro
SC7_DB_USER_WRITE=seiscomp_rw
SC7_DB_PASS_WRITE=seiscomp_rw

# SeisComP Setup (optional)
SC7_AGENCY_ID=YOUR_AGENCY
SC7_DATACENTER_ID=YOUR_DATACENTER
SC7_ORGANIZATION=Your Organization
SC7_EVENTID_PREFIX=YOUR_PREFIX

# Messaging Configuration
SC7_MESSAGING_HOST=scmaster
SC7_MESSAGING_QUEUE=production

# noVNC Configuration
VNC_USER=novncuser
VNC_PASS=novncpass
VNC_PW=vncpassword
VNC_RESOLUTION=1920x1080

# Record Stream (for scrttv real-time waveforms)
# SC7_RECORD_STREAM=slink://seedlink.example.com:18000
# SC7_RECORD_STREAM=sdsarchive:///opt/seiscomp/var/lib/archive
```

### Step 3: Start Services

```bash
# Start all services
docker-compose up -d

# Or start services in stages
docker-compose up -d db scmaster    # Start core services first
docker-compose up -d                # Start remaining services
```

### Step 4: Verify Installation

```bash
# Check all services are running
docker-compose ps

# Check scmaster logs
docker-compose logs scmaster

# Verify database connection
docker-compose exec db pg_isready -U seiscomp
```

## Configuration

### Configuration Files

All SeisComP configuration files are stored in `./config/` and mounted to `/opt/seiscomp/etc` in all containers:

```
config/
├── scmaster.cfg              # scmaster messaging configuration
├── global/
│   ├── database.cfg          # Database connection settings
│   └── global.cfg            # Global SeisComP settings
└── modules/
    ├── scolv.cfg            # scolv GUI configuration
    ├── scrttv.cfg           # scrttv GUI configuration
    └── scwfparam.cfg        # scwfparam configuration
```

### Volume Mounts

All SeisComP services mount the same volumes:

| Volume | Mount Point | Type | Purpose |
|--------|------------|------|---------|
| `./config` | `/opt/seiscomp/etc` | Read-Write | Configuration files (all services need to read, some write during init) |
| `./data` | `/opt/seiscomp/data` | Read-Write | Data directory (archives, maps, station data) |
| `./db/data` | `/var/lib/postgresql/data` | Read-Write | Database files (only `db` service) |

**Why all services mount config and data?**
- **Config**: `entrypoint.sh` generates config files at startup, and services may write temporary files
- **Data**: Services may write logs, cache, or intermediate results to the data directory
- **Simplicity**: Same mount pattern for all services keeps things simple and helps prevent permission issues

**Note**: `/opt/seiscomp/var` (logs, runtime files) is **not** mounted - it's container-local and ephemeral (logs are temporary).

Want more details? Check out `VOLUME_MOUNTS.md` for a deeper dive into volume strategies.

### Key Configuration Files

#### `config/scmaster.cfg`

Main messaging server configuration. Key settings:

- `interface.bind`: Messaging interface (default: `0.0.0.0:18180`)
- `queues.production.processors.messages.dbstore.proxy`: Database proxy for GUI apps (enabled by default)
- Database connections for read/write operations

#### `config/global/global.cfg`

Global SeisComP settings:

- `connection.server`: Default messaging server (default: `scmaster/production`)
- Module-specific global settings

#### `config/modules/*.cfg`

Module-specific configurations for GUI applications and processing modules.

### Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `SC7_DB_HOST` | Database hostname | `db` |
| `SC7_DB_PORT` | Database port | `5432` |
| `SC7_DB_NAME` | Database name | `seiscomp` |
| `SC7_DB_USER_READ` | Read-only database user | `seiscomp_ro` |
| `SC7_DB_PASS_READ` | Read-only database password | `seiscomp_ro` |
| `SC7_DB_USER_WRITE` | Write database user | `seiscomp_rw` |
| `SC7_DB_PASS_WRITE` | Write database password | `seiscomp_rw` |
| `SC7_MESSAGING_HOST` | Messaging server host | `scmaster` |
| `SC7_MESSAGING_QUEUE` | Messaging queue name | `production` |
| `SC7_AGENCY_ID` | Agency ID for seiscomp setup | (empty) |
| `SC7_DATACENTER_ID` | Datacenter ID | (empty) |
| `SC7_ORGANIZATION` | Organization name | (empty) |
| `SC7_EVENTID_PREFIX` | Event ID prefix | (empty) |
| `SC7_RECORD_STREAM` | Record stream source for scrttv | (empty) |
| `VNC_USER` | noVNC desktop user | `novncuser` |
| `VNC_PASS` | noVNC user password | `novncpass` |
| `VNC_PW` | VNC connection password | `vncpassword` |
| `VNC_RESOLUTION` | Desktop resolution | `1920x1080` |

### Overriding Configuration

To override configuration without modifying files directly:

1. **Environment Variables**: Set in `docker-compose.yml` or `.env` file
2. **Config Files**: Edit files in `./config/` directory
3. **Volume Mounts**: Mount custom config directories

**Tip**: Set `SC7_OVERWRITE_CONFIG=true` if you want to force regeneration of config files from environment variables (useful when testing different configurations).

## Usage

### Accessing the GUI

1. **Open Web Browser**: Navigate to `http://localhost:6080`
2. **Enter VNC Password**: Default is `vncpassword` (set via `VNC_PW`)
3. **Launch Applications**: Open a terminal in the desktop and run:
   ```bash
   scolv    # Origin Locator View
   scrttv   # Real-time Trace View
   scmv     # Map View
   ```

### Running Command-Line Tools

#### From noVNC Container

```bash
# Access the container
docker-compose exec novnc bash

# Or access as GUI user
docker-compose exec -u novncuser novnc bash

# Run SeisComP commands
scart -I file.mseed $SEISCOMP_ROOT/var/lib/archive
```

#### From Service Containers

```bash
# Access any service container
docker-compose exec scmaster bash

# Run SeisComP commands
seiscomp print config scmaster
```

### Managing Services

```bash
# Start services
docker-compose up -d

# Stop services
docker-compose stop

# Restart a specific service
docker-compose restart scmaster

# View logs
docker-compose logs -f scmaster

# Check service status
docker-compose ps
```

## Services

### Database Service (`db`)

- **Image**: `postgres:16`
- **Port**: `5433:5432` (host:container)
- **Volume**: `./db/data:/var/lib/postgresql/data`
- **Health Check**: Automatic readiness check
- **Users**: 
  - Admin: `seiscomp/seiscomp`
  - Read-only: `seiscomp_ro/seiscomp_ro`
  - Read-write: `seiscomp_rw/seiscomp_rw`

### Core Services

#### `scmaster`

Central messaging hub and database coordinator.

- **Port**: `18180` (messaging)
- **Role**: Initializes database schema, coordinates messaging
- **Dependencies**: `base` (image), `db` (should be healthy)
- **Health Check**: Process check with 120s start period
- **Startup Order**: Starts after database is healthy (automatic)

#### Processing Services

All processing services connect to `scmaster` for messaging:

| Service | Purpose | Dependencies | Status |
|---------|---------|-------------|--------|
| `scautopick` | Automatic phase picking | `base`, `scmaster` | Running |
| `scevent` | Event association | `base`, `scmaster` | Running |
| `scwfparam` | Waveform parameter calculation | `base`, `scmaster` | Running |
| `scmag` | Magnitude calculation | `base`, `scmaster` | Running |
| `scamp` | Amplitude processing | `base`, `scmaster` | Running |
| `scdb` | Database interface | `base`, `scmaster` | Running |
| `scimport` | Data import | `base`, `scmaster` | Running |

**Dependencies**: All processing services depend on:
- `base`: Base image with SeisComP installed
- `scmaster`: Should be healthy before processing services start (Docker Compose handles this automatically)

**Note**: Some services may restart if there's no data to process - this is totally normal and expected behavior, so don't worry if you see it!

### GUI Service (`novnc`)

Web-based desktop environment with SeisComP GUI applications.

- **Port**: `6080` (HTTP)
- **Desktop**: XFCE on Ubuntu 24.04
- **VNC Server**: x11vnc
- **Web Interface**: noVNC
- **Applications**: scolv, scrttv, scmv, scart, and other SeisComP tools
- **Dependencies**: `base`, `db`, `scmaster`
  - Requires database for direct database connections (hybrid mode)
  - Requires scmaster for messaging and real-time updates

## Troubleshooting

### Services Not Starting

If a service isn't starting, don't panic! Here's how to troubleshoot:

**First, check the service logs:**
```bash
docker-compose logs <service-name>
```

**Common issues and quick fixes:**
- **Database not ready**: Services automatically wait for the database health check - just give it a minute or two
- **GSM installation failed**: Check your internet connection and try again
- **Configuration errors**: Double-check your config files in `./config/` - typos happen to the best of us!

### Initialization Error

If you're getting "Initialization error" (on a new server or after deleting volumes), here's how to fix it:

**For Fresh Server (First Time Setup):**
```bash
# 1. Make sure base image is built
./build.sh

# 2. Verify init-db.sh exists (creates database users)
ls -la init-db.sh

# 3. Start database first, wait for it to be ready
docker-compose up -d db
sleep 15  # Wait for database initialization

# 4. Verify database users were created
docker-compose exec db psql -U seiscomp -d seiscomp -c "\du"

# 5. Start scmaster with forced initialization
SC7_OVERWRITE_CONFIG=true docker-compose up -d scmaster

# 6. Check logs to see what's happening
docker-compose logs -f scmaster
```

**For After Deleting Volumes:**
```bash
# Quick fix: Force re-initialization
SC7_OVERWRITE_CONFIG=true docker-compose up -d

# Or clean start:
docker-compose down -v
rm -rf config/*
SC7_OVERWRITE_CONFIG=true docker-compose up -d
```

**Why this happens**: 
- **Fresh server**: Database needs time to initialize, and config files need to be created
- **After deleting volumes**: Old config files might still exist, preventing `seiscomp setup` from running

**Diagnostic tip**: Check the logs first to see the actual error:
```bash
docker-compose logs scmaster | grep -i "error\|fail\|initialization" | tail -20
```

See `TROUBLESHOOTING_INIT.md` for detailed troubleshooting steps and diagnostic commands.

### Database Connection Issues

**Verify database is healthy:**
```bash
docker-compose exec db pg_isready -U seiscomp
```

**Check database logs:**
```bash
docker-compose logs db
```

**Test connection:**
```bash
docker-compose exec db psql -U seiscomp -d seiscomp -c "SELECT version();"
```

### GUI Connection Issues

**Verify noVNC is running:**
```bash
docker-compose ps novnc
docker-compose logs novnc
```

**Check VNC server:**
```bash
docker-compose exec novnc ps aux | grep x11vnc
```

**Access issues:**
- Verify port 6080 is not blocked by firewall
- Check VNC password is correct
- Ensure browser supports WebSocket connections

### Messaging Connection Issues

If you're having trouble with messaging connections, let's troubleshoot step by step:

**First, verify scmaster is running:**
```bash
docker-compose ps scmaster
docker-compose logs scmaster | grep -i "listening\|error"
```

**Test messaging connection:**
```bash
docker-compose exec scmaster netstat -tlnp | grep 18180
```

**Check GUI config:**
```bash
docker-compose exec novnc cat /opt/seiscomp/etc/modules/scolv.cfg
```

If things still aren't working, check the logs - they usually tell you what's wrong!

### Service Restart Loops

Some services may restart if:
- No data to process (normal behavior)
- Configuration errors (check logs)
- Connection issues (verify scmaster and database)

**Investigate:**
```bash
docker-compose logs <service-name> | tail -50
docker-compose ps <service-name>
```

## Maintenance

### Backup Database

```bash
# Create backup
docker-compose exec db pg_dump -U seiscomp seiscomp > backup_$(date +%Y%m%d).sql

# Compressed backup
docker-compose exec db pg_dump -U seiscomp seiscomp | gzip > backup_$(date +%Y%m%d).sql.gz
```

### Restore Database

```bash
# From SQL file
docker-compose exec -T db psql -U seiscomp seiscomp < backup.sql

# From compressed backup
gunzip < backup.sql.gz | docker-compose exec -T db psql -U seiscomp seiscomp
```

### Update Services

```bash
# Pull latest code
git pull

# Rebuild images
docker-compose build

# Restart services
docker-compose up -d
```

### Clean Up

```bash
# Stop and remove containers
docker-compose down

# Remove volumes (WARNING: deletes all data)
docker-compose down -v

# Remove images
docker-compose down --rmi all
```

### Log Management

```bash
# View logs
docker-compose logs -f

# View specific service logs
docker-compose logs -f scmaster

# Export logs
docker-compose logs > all_logs.txt
```

## Security

### Production Deployment Considerations

1. **Change Default Passwords**: Update all default passwords in `.env` file
2. **Network Security**: Use Docker networks and firewalls to restrict access
3. **Database Security**: Use strong passwords and limit database access
4. **VNC Security**: Change VNC password and consider VPN for remote access
5. **Secrets Management**: Use Docker secrets or external secret management
6. **Regular Updates**: Keep Docker images and SeisComP packages updated
7. **Backup Strategy**: Implement regular automated backups

### Recommended Security Practices

- Use environment variables for sensitive data (not in docker-compose.yml)
- Restrict port exposure (only expose necessary ports)
- Use read-only volumes where possible
- Implement network policies
- Regular security audits
- Monitor logs for suspicious activity

## References

### Official Documentation

- [SeisComP Documentation](https://docs.gempa.de/seiscomp/current/)
- [SeisComP Applications](https://www.seiscomp.de/doc/apps/)
- [GSM Installation Guide](https://docs.gempa.de/seiscomp/current/base/installation.html#gsm)
- [scmaster Configuration](https://www.seiscomp.de/doc/apps/scmaster.html)

### Related Resources

- [Docker Documentation](https://docs.docker.com/)
- [Docker Compose Documentation](https://docs.docker.com/compose/)
- [PostgreSQL Documentation](https://www.postgresql.org/docs/)

## License

This containerization setup is provided as-is. SeisComP itself is licensed separately by gempa GmbH. Please refer to the [SeisComP License](https://www.seiscomp.de/) for details.

## Support

For issues related to:
- **Container setup**: Open an issue in this repository
- **SeisComP functionality**: Refer to [SeisComP Support](https://www.seiscomp.de/support/)
- **GSM packages**: Contact [Gempa Support](https://www.gempa.de/)

---

**Version**: 1.0.0  
**Last Updated**: 2026  
**Maintained by**: Sai Tun Nay Lin
