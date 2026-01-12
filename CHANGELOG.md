# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-01-10

### Added
- Initial production-ready release
- Docker Compose setup for SeisComP microservices
- PostgreSQL 16 database service with read/write user separation
- scmaster messaging hub with database proxy support
- Processing services: scautopick, scevent, scwfparam, scmag, scamp, scdb, scimport
- noVNC GUI container with XFCE desktop
- Automated SeisComP installation via GSM
- Health checks for database and scmaster
- Configuration file management
- Environment variable support
- Build script for automated image building
- Comprehensive documentation

### Configuration
- scmaster.cfg with proper queue and database proxy configuration
- Global configuration files (database.cfg, global.cfg)
- Module-specific configurations (scolv.cfg, scrttv.cfg, scwfparam.cfg)
- Default messaging server set to scmaster/production

### Security
- Separate read-only and read-write database users
- Configurable passwords via environment variables
- VNC password protection
- Proper file permissions

### Documentation
- Comprehensive README.md
- Deployment guide (DEPLOYMENT.md)
- Troubleshooting section
- Service architecture documentation

## [Unreleased]

### Planned
- Kubernetes deployment manifests
- Helm charts
- Monitoring integration (Prometheus/Grafana)
- Automated testing
- CI/CD pipeline
- Additional SeisComP modules support

---

[1.0.0]: https://github.com/saitunnaylin/seiscomp-container/releases/tag/v1.0.0
