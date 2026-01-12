# Production Deployment Guide

This guide walks you through deploying SeisComP Container in a production environment. Don't worry - we'll take it step by step!

## Pre-Deployment Checklist

Before you start, here's a quick checklist (don't stress if you don't have everything yet - we can set things up as we go):

- [ ] System has enough resources (8GB+ RAM, 20GB+ disk recommended)
- [ ] Docker and Docker Compose installed
- [ ] Network ports available (5433, 18180, 6080) - or you can change these if needed
- [ ] Firewall rules configured (if applicable)
- [ ] Backup strategy in mind (we'll cover this)
- [ ] Monitoring solution ready (optional but recommended)
- [ ] SSL certificates (if using HTTPS - optional for internal deployments)

## Deployment Steps

### 1. System Preparation

First, let's make sure your system is ready. If you already have Docker installed, you can skip the installation steps.

```bash
# Update system (good practice)
sudo apt-get update && sudo apt-get upgrade -y

# Install Docker (if not already installed)
# You can check with: docker --version
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh

# Install Docker Compose (if not already installed)
# Check with: docker compose version
sudo apt-get install docker-compose-plugin

# Add your user to docker group (so you don't need sudo)
sudo usermod -aG docker $USER
newgrp docker  # or log out and back in
```

### 2. Repository Setup

```bash
# Clone repository
git clone git@github.com:saitunnaylin/seiscomp-container.git
cd seiscomp-container

# Create necessary directories
mkdir -p db/data config data logs backups
```

### 3. Configuration

#### Create `.env` File

```bash
cp .env.example .env  # If example exists
# Or create manually
nano .env
```

**Production `.env` template:**

```bash
# Database Configuration
SC7_DB_HOST=db
SC7_DB_PORT=5432
SC7_DB_NAME=seiscomp
SC7_DB_USER_READ=seiscomp_ro
SC7_DB_PASS_READ=<STRONG_PASSWORD>
SC7_DB_USER_WRITE=seiscomp_rw
SC7_DB_PASS_WRITE=<STRONG_PASSWORD>

# SeisComP Configuration
SC7_AGENCY_ID=YOUR_AGENCY
SC7_DATACENTER_ID=YOUR_DATACENTER
SC7_ORGANIZATION=Your Organization Name
SC7_EVENTID_PREFIX=YOUR_PREFIX

# Messaging
SC7_MESSAGING_HOST=scmaster
SC7_MESSAGING_QUEUE=production

# noVNC Security
VNC_USER=admin
VNC_PASS=<STRONG_PASSWORD>
VNC_PW=<STRONG_VNC_PASSWORD>
VNC_RESOLUTION=1920x1080

# Record Stream (if applicable)
SC7_RECORD_STREAM=slink://your-seedlink-server:18000
```

#### Secure Configuration Files

```bash
# Set proper permissions
chmod 600 .env
chmod -R 755 config/
```

### 4. Build Images

```bash
# Build base image (takes 10-30 minutes)
./build.sh

# Verify build
docker images | grep seiscomp
```

### 5. Initial Deployment

**Important**: Services must be started in dependency order:

```bash
# Step 1: Start base and database (foundation)
docker-compose up -d base db

# Step 2: Wait for database to be healthy, then start scmaster
docker-compose up -d scmaster

# Step 3: Wait for scmaster to be healthy, then start processing services
docker-compose up -d scautopick scevent scwfparam scmag scamp scdb scimport

# Step 4: Start GUI service (depends on db and scmaster)
docker-compose up -d novnc

# Or start all at once (Docker Compose handles dependencies automatically)
docker-compose up -d

# Verify all services
docker-compose ps
```

**Service Startup Order:**
1. `base` - Base image (build only)
2. `db` - Database (must be healthy)
3. `scmaster` - Messaging hub (depends on: base, db)
4. Processing services - (depend on: base, scmaster)
5. `novnc` - GUI (depends on: base, db, scmaster)

### 6. Post-Deployment Verification

```bash
# Check all services are running
docker-compose ps

# Verify database
docker-compose exec db pg_isready -U seiscomp

# Check scmaster
docker-compose logs scmaster | grep -i "listening\|ready"

# Test GUI access
curl -I http://localhost:6080
```

## Network Configuration

### Firewall Rules

```bash
# Allow required ports
sudo ufw allow 5433/tcp   # PostgreSQL (if external access needed)
sudo ufw allow 18180/tcp  # scmaster messaging
sudo ufw allow 6080/tcp    # noVNC GUI
```

### Reverse Proxy (Optional)

For HTTPS access, configure nginx or traefik:

```nginx
# nginx example
server {
    listen 443 ssl;
    server_name seiscomp.example.com;
    
    ssl_certificate /path/to/cert.pem;
    ssl_certificate_key /path/to/key.pem;
    
    location / {
        proxy_pass http://localhost:6080;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
    }
}
```

## Monitoring

### Health Checks

```bash
# Create health check script
cat > /usr/local/bin/seiscomp-health.sh << 'EOF'
#!/bin/bash
docker-compose ps | grep -q "Up.*healthy" || exit 1
docker-compose exec db pg_isready -U seiscomp || exit 1
docker-compose exec scmaster pgrep -f scmaster || exit 1
EOF

chmod +x /usr/local/bin/seiscomp-health.sh
```

### Log Monitoring

```bash
# Set up log rotation
sudo nano /etc/logrotate.d/seiscomp

# Content:
/var/lib/docker/containers/*/*-json.log {
    daily
    rotate 7
    compress
    delaycompress
    missingok
    notifempty
}
```

## Backup Strategy

### Automated Backups

Create backup script:

```bash
#!/bin/bash
# /usr/local/bin/seiscomp-backup.sh

BACKUP_DIR="/backups/seiscomp"
DATE=$(date +%Y%m%d_%H%M%S)
mkdir -p $BACKUP_DIR

# Database backup
docker-compose exec -T db pg_dump -U seiscomp seiscomp | gzip > $BACKUP_DIR/db_$DATE.sql.gz

# Config backup
tar -czf $BACKUP_DIR/config_$DATE.tar.gz config/

# Keep only last 30 days
find $BACKUP_DIR -name "*.gz" -mtime +30 -delete
find $BACKUP_DIR -name "*.tar.gz" -mtime +30 -delete
```

Add to crontab:

```bash
# Daily backup at 2 AM
0 2 * * * /usr/local/bin/seiscomp-backup.sh
```

## Updates and Upgrades

### Updating SeisComP

```bash
# 1. Backup current setup
./backup.sh

# 2. Pull latest code
git pull

# 3. Rebuild images
docker-compose build

# 4. Update packages in containers
docker-compose exec scmaster /opt/gsm/gsm update -y

# 5. Restart services
docker-compose restart
```

### Rolling Updates

```bash
# Update one service at a time
docker-compose stop scmaster
docker-compose build scmaster
docker-compose up -d scmaster

# Wait for health check
docker-compose ps scmaster

# Continue with next service
```

## Disaster Recovery

### Recovery Procedure

```bash
# 1. Stop all services
docker-compose down

# 2. Restore database
gunzip < backup.sql.gz | docker-compose exec -T db psql -U seiscomp seiscomp

# 3. Restore configuration
tar -xzf config_backup.tar.gz

# 4. Start services
docker-compose up -d
```

## Performance Tuning

### Database Optimization

Edit `docker-compose.yml` to add database tuning:

```yaml
db:
  environment:
    POSTGRES_SHARED_BUFFERS: 256MB
    POSTGRES_EFFECTIVE_CACHE_SIZE: 1GB
    POSTGRES_MAINTENANCE_WORK_MEM: 64MB
```

### Resource Limits

Add resource limits to services:

```yaml
services:
  scmaster:
    deploy:
      resources:
        limits:
          cpus: '2'
          memory: 2G
        reservations:
          cpus: '1'
          memory: 1G
```

## Troubleshooting Production Issues

### Service Failures

```bash
# Check service status
docker-compose ps

# View recent logs
docker-compose logs --tail=100 <service>

# Restart failed service
docker-compose restart <service>
```

### Performance Issues

```bash
# Check resource usage
docker stats

# Database performance
docker-compose exec db psql -U seiscomp -c "SELECT * FROM pg_stat_activity;"
```

### Network Issues

```bash
# Test connectivity
docker-compose exec scmaster ping db
docker-compose exec scmaster nc -zv scmaster 18180
```

## Maintenance Windows

### Scheduled Maintenance

```bash
# 1. Notify users
# 2. Stop services gracefully
docker-compose stop

# 3. Perform maintenance
# (updates, backups, etc.)

# 4. Restart services
docker-compose up -d

# 5. Verify health
docker-compose ps
```

---

For additional support, refer to the main [README.md](README.md) or open an issue in the repository.
