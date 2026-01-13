# Project Structure

This document describes the structure of the SeisComP Container repository.

## Directory Structure

```
seiscomp-container/
├── README.md                 # Main documentation
├── DEPLOYMENT.md             # Production deployment guide
├── QUICKSTART.md             # Quick start guide
├── CHANGELOG.md              # Version history
├── CONTRIBUTING.md           # Contribution guidelines
├── LICENSE                   # License information
├── .gitignore               # Git ignore rules
├── .env.example             # Environment variables template
│
├── docker-compose.yml       # Service definitions
├── Dockerfile               # Service container image
├── base.Dockerfile          # Base image with SeisComP
├── novnc.Dockerfile         # GUI container image
├── entrypoint.sh            # Container startup script
├── init-db.sh               # Database initialization script
├── install-seiscomp.sh      # SeisComP installation script
├── build.sh                 # Build automation script
│
├── config/                  # SeisComP configuration files
│   ├── scmaster.cfg         # scmaster messaging config
│   ├── global/
│   │   ├── database.cfg     # Database connection
│   │   └── global.cfg       # Global settings
│   └── modules/
│       ├── scolv.cfg        # scolv GUI config
│       ├── scrttv.cfg       # scrttv GUI config
│       └── scwfparam.cfg    # scwfparam config
│
├── db/                      # Database files
│   ├── data/                # PostgreSQL data (gitignored)
│   └── (data files)         # Database data files
│
├── data/                    # SeisComP data directory
│
└── gsm/                     # GSM configuration
    └── gsm.conf             # GSM config file
```

## Key Files

### Configuration Files

- **docker-compose.yml**: Defines all services, networks, and volumes
- **config/**: SeisComP configuration files (mounted to containers)
- **.env**: Environment variables (create from .env.example)

### Docker Files

- **base.Dockerfile**: Base image with SeisComP pre-installed
- **Dockerfile**: Service container image (uses base image)
- **novnc.Dockerfile**: GUI container with XFCE and noVNC
- **entrypoint.sh**: Container initialization and service startup

### Scripts

- **build.sh**: Automated build script
- **install-seiscomp.sh**: SeisComP installation via GSM

### Documentation

- **README.md**: Comprehensive documentation
- **DEPLOYMENT.md**: Production deployment guide
- **QUICKSTART.md**: Quick reference
- **CHANGELOG.md**: Version history

## Volume Mounts

- `./config` → `/opt/seiscomp/etc` (configuration)
- `./data` → `/opt/seiscomp/data` (data)
- `./db/data` → `/var/lib/postgresql/data` (database)

## Important Notes

- Database data (`db/data/`) is gitignored - contains actual data
- Configuration files in `config/` are version controlled
- Environment variables in `.env` are gitignored (use .env.example)
