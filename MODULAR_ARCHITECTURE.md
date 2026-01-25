# Modular Architecture for SeisComP Services

## Overview

This project has been refactored from a monolithic single-image approach to a modular architecture where each SeisComP service has its own Dockerfile and entrypoint script. This makes it easier to:

- Configure each module independently
- Maintain and update individual services
- Debug issues specific to a module
- Add new modules without affecting others
- Understand the configuration requirements for each service

## Directory Structure

```
seiscomp-container/
├── dockerfiles/              # Module-specific Dockerfiles
│   ├── scmaster.Dockerfile
│   ├── scautopick.Dockerfile
│   ├── scevent.Dockerfile
│   ├── scwfparam.Dockerfile
│   ├── scmag.Dockerfile
│   ├── scamp.Dockerfile
│   ├── scdb.Dockerfile
│   └── scimport.Dockerfile
├── entrypoints/              # Module-specific entrypoint scripts
│   ├── scmaster-entrypoint.sh
│   ├── scautopick-entrypoint.sh
│   ├── scevent-entrypoint.sh
│   ├── scwfparam-entrypoint.sh
│   ├── scmag-entrypoint.sh
│   ├── scamp-entrypoint.sh
│   ├── scdb-entrypoint.sh
│   └── scimport-entrypoint.sh
├── scripts/
│   └── entrypoint-common.sh  # Shared common functions
├── base.Dockerfile           # Base image with SeisComP installed
├── docker-compose.yml        # Service definitions
└── ...
```

## Architecture Components

### 1. Base Image (`base.Dockerfile`)

The base image contains:
- SeisComP installation (via GSM or direct download)
- Common dependencies
- sysop user setup
- Basic system configuration

All module-specific images build from this base.

### 2. Common Entrypoint Functions (`scripts/entrypoint-common.sh`)

Shared functions used by all modules:
- `setup_sysop_user()` - Creates and configures the sysop user
- `wait_for_db()` - Waits for PostgreSQL and creates database users
- `verify_seiscomp()` - Verifies SeisComP installation
- `setup_directories()` - Creates required directory structure
- `install_dependencies()` - Installs SeisComP dependencies
- `setup_environment()` - Sets up environment variables
- `configure_database()` - Configures database connection

### 3. Module-Specific Dockerfiles (`dockerfiles/*.Dockerfile`)

Each module has its own Dockerfile that:
- Extends the base image
- Copies the common entrypoint script
- Copies the module-specific entrypoint script
- Sets module-specific environment variables
- Defines the CMD to run the entrypoint

### 4. Module-Specific Entrypoints (`entrypoints/*-entrypoint.sh`)

Each module has its own entrypoint script that:
- Sources the common functions
- Runs common setup steps
- Performs module-specific configuration
- Starts the module service

## Module Descriptions

### scmaster
- **Purpose**: Messaging server and database manager
- **Special Configuration**: 
  - Initializes database schema
  - Runs `seiscomp setup`
  - Creates `scmaster.cfg` with queue configuration
  - Uses write database user
- **Port**: 18180

### scautopick
- **Purpose**: Automatic picker module
- **Configuration**: Creates `modules/scautopick.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scevent
- **Purpose**: Event associator module
- **Configuration**: Creates `modules/scevent.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scwfparam
- **Purpose**: Waveform parameter processor
- **Configuration**: Creates `modules/scwfparam.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scmag
- **Purpose**: Magnitude calculator module
- **Configuration**: Creates `modules/scmag.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scamp
- **Purpose**: Amplitude processor module
- **Configuration**: Creates `modules/scamp.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scdb
- **Purpose**: Database interface module
- **Configuration**: Creates `modules/scdb.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

### scimport
- **Purpose**: Data import module
- **Configuration**: Creates `modules/scimport.cfg` with messaging connection
- **Dependencies**: Requires scmaster to be healthy

## Configuration Files

All configuration files are stored in `./config/` and mounted to `/opt/seiscomp/etc`:

```
config/
├── scmaster.cfg              # scmaster messaging configuration
├── global/
│   ├── database.cfg          # Database connection (auto-generated)
│   └── global.cfg            # Global SeisComP settings (from setup)
└── modules/
    ├── scautopick.cfg        # Module-specific configs
    ├── scevent.cfg
    ├── scwfparam.cfg
    ├── scmag.cfg
    ├── scamp.cfg
    ├── scdb.cfg
    └── scimport.cfg
```

## Building and Running

### Build all services:
```bash
docker-compose build
```

### Build a specific service:
```bash
docker-compose build scmaster
```

### Start all services:
```bash
docker-compose up -d
```

### Start a specific service:
```bash
docker-compose up -d scmaster
```

### View logs:
```bash
docker-compose logs -f scmaster
```

## Adding a New Module

To add a new SeisComP module:

1. **Create the Dockerfile** (`dockerfiles/newmodule.Dockerfile`):
```dockerfile
ARG BASE_IMAGE=seiscomp-base:latest
FROM --platform=linux/amd64 ${BASE_IMAGE}

WORKDIR /opt/seiscomp

ENV SC7_SERVICE=newmodule
ENV SC7_MESSAGING_HOST=scmaster
ENV SC7_MESSAGING_QUEUE=production

COPY scripts/entrypoint-common.sh /usr/local/bin/entrypoint-common.sh
RUN chmod +x /usr/local/bin/entrypoint-common.sh

COPY entrypoints/newmodule-entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

CMD ["/usr/local/bin/entrypoint.sh"]
```

2. **Create the entrypoint** (`entrypoints/newmodule-entrypoint.sh`):
```bash
#!/usr/bin/env bash
set -euo pipefail

echo "[newmodule] Starting newmodule service"

source /usr/local/bin/entrypoint-common.sh

setup_sysop_user
verify_seiscomp
setup_directories
install_dependencies
setup_environment
wait_for_db
configure_database

# Module-specific configuration
mkdir -p "$SEISCOMP_CONFIG_DIR/modules"
NEWMODULE_CFG="$SEISCOMP_CONFIG_DIR/modules/newmodule.cfg"

if [[ "$SC7_OVERWRITE_CONFIG" == "true" ]] || [[ ! -f "$NEWMODULE_CFG" ]] || [[ ! -s "$NEWMODULE_CFG" ]]; then
  echo "[newmodule] Creating newmodule.cfg..."
  SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
  SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
  
  cat > "$NEWMODULE_CFG" <<EOF
connection.server = ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE}
EOF
  
  chown sysop:sysop "$NEWMODULE_CFG" 2>/dev/null || true
fi

# Start service
export SEISCOMP_ROOT="$SEISCOMP_DIR"
export PATH="${SEISCOMP_DIR}/bin:${PATH}"
if [[ -d "${SEISCOMP_DIR}/lib" ]]; then
  export LD_LIBRARY_PATH="${SEISCOMP_DIR}/lib:${LD_LIBRARY_PATH:-}"
fi

SC7_MESSAGING_HOST="${SC7_MESSAGING_HOST:-scmaster}"
SC7_MESSAGING_QUEUE="${SC7_MESSAGING_QUEUE:-production}"
SC7_EXTRA_ARGS="${SC7_EXTRA_ARGS:-}"

exec runuser -u sysop -- bash -c "source /home/sysop/.seiscomp_env && ${SEISCOMP_DIR}/bin/seiscomp exec newmodule -H ${SC7_MESSAGING_HOST}/${SC7_MESSAGING_QUEUE} $SC7_EXTRA_ARGS"
```

3. **Add to docker-compose.yml**:
```yaml
  newmodule:
    build:
      context: .
      dockerfile: dockerfiles/newmodule.Dockerfile
      args:
        BASE_IMAGE: seiscomp-base:latest
      pull: false
    image: seiscomp-newmodule:latest
    container_name: seiscomp-newmodule
    platform: linux/amd64
    depends_on:
      base:
        condition: service_started
      scmaster:
        condition: service_healthy
    environment:
      SC7_DB_HOST: db
      SC7_DB_PORT: 5432
      SC7_DB_NAME: seiscomp
      SC7_DB_USER_READ: seiscomp_ro
      SC7_DB_PASS_READ: seiscomp_ro
      SC7_DB_USER_WRITE: seiscomp_rw
      SC7_DB_PASS_WRITE: seiscomp_rw
      SC7_MESSAGING_HOST: scmaster
      SC7_MESSAGING_QUEUE: production
    volumes:
      - ./config:/opt/seiscomp/etc
      - ./data:/opt/seiscomp/data
    restart: unless-stopped
```

4. **Make executable**:
```bash
chmod +x entrypoints/newmodule-entrypoint.sh
```

## Benefits of Modular Architecture

1. **Clear Separation of Concerns**: Each module has its own configuration and startup logic
2. **Easier Debugging**: Issues can be isolated to specific modules
3. **Independent Updates**: Update one module without affecting others
4. **Better Maintainability**: Smaller, focused files are easier to understand and modify
5. **Flexibility**: Easy to add, remove, or modify individual modules
6. **Configuration Clarity**: Each module's configuration requirements are explicit

## Migration Notes

The old monolithic `Dockerfile` and `entrypoint.sh` are still present for reference but are no longer used. The `seiscomp-service` build service has been removed from `docker-compose.yml` in favor of individual service builds.
