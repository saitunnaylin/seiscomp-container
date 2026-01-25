# Troubleshooting Initialization Errors

If you're getting "Initialization error", this guide will help you fix it. This can happen on:
- **Fresh server installations** (new server, first time setup)
- **After deleting volumes** (cleanup and restart)
- **After updating** (configuration changes)

Let's diagnose and fix it!

## Quick Diagnosis

First, let's see what's actually failing:

```bash
# Check scmaster logs for the actual error
docker-compose logs scmaster | grep -i "error\|fail\|initialization" | tail -20

# Check if database is ready
docker-compose ps db

# Check database connection
docker-compose exec db pg_isready -U seiscomp
```

## Quick Fix for Fresh Server

If this is a **new server** (first time installation):

```bash
# 1. Make sure base image is built
./build.sh

# 2. Start database first and wait for it
docker-compose up -d db
# Wait 10-20 seconds for database to initialize

# 3. Check database is healthy
docker-compose ps db
# Should show "healthy"

# 4. Start scmaster with forced initialization
SC7_OVERWRITE_CONFIG=true docker-compose up -d scmaster

# 5. Wait a minute, then check logs
docker-compose logs scmaster | tail -30

# 6. If scmaster is running, start other services
docker-compose up -d
```

## Quick Fix for After Deleting Volumes

After deleting volumes, you need to force a fresh initialization:

```bash
# 1. Stop all containers
docker-compose down

# 2. Remove old config files (if they exist)
rm -rf config/*

# 3. Set environment variable to force re-initialization
export SC7_OVERWRITE_CONFIG=true

# 4. Start services (database first, then scmaster)
docker-compose up -d db
# Wait for database to be healthy
docker-compose up -d scmaster
# Wait a bit, then start other services
docker-compose up -d
```

## Step-by-Step Solution

### Option 1: Clean Start with Environment Variable

```bash
# Stop everything
docker-compose down -v  # -v removes volumes

# Clean config directory (optional but recommended)
rm -rf config/* db/data/*

# Start with overwrite config enabled
SC7_OVERWRITE_CONFIG=true docker-compose up -d
```

### Option 2: Manual Cleanup

```bash
# 1. Stop containers
docker-compose down

# 2. Remove old config files
rm -rf config/global.cfg config/global/database.cfg config/scmaster.cfg

# 3. Start services
docker-compose up -d
```

### Option 3: Check Logs First

```bash
# Check what's actually failing
docker-compose logs scmaster | grep -i "error\|fail\|initialization"

# Check database initialization
docker-compose logs db | tail -50

# Check if database users exist
docker-compose exec db psql -U seiscomp -d seiscomp -c "\du"
```

## Common Issues on Fresh Servers

### Issue 1: Base Image Not Built

**Problem**: Base image doesn't exist, causing build failures.

**Solution**:
```bash
# Build the base image first (this takes 10-30 minutes)
./build.sh

# Verify it was created
docker images | grep seiscomp-base

# Then start services
docker-compose up -d
```

### Issue 2: Database Not Ready When scmaster Starts

**Problem**: Even with health checks, sometimes scmaster starts before database users are created.

**Solution**:
```bash
# Start database first
docker-compose up -d db

# Wait for database to be fully ready (check logs)
docker-compose logs db | grep -i "ready\|database system is ready"

# Wait an additional 10 seconds for user creation
sleep 10

# Then start scmaster
docker-compose up -d scmaster

# Check scmaster logs
docker-compose logs -f scmaster
```

### Issue 3: Config Directory Permissions

**Problem**: Config directory doesn't exist or has wrong permissions.

**Solution**:
```bash
# Create config directory structure
mkdir -p config/global config/modules config/init

# Set proper permissions
chmod -R 755 config/

# Then start services
docker-compose up -d
```

### Issue 4: Database Users Not Created

**Problem**: Database users (seiscomp_ro, seiscomp_rw) don't exist.

**Check first**:
```bash
# Check if users exist
docker-compose exec db psql -U seiscomp -d seiscomp -c "\du"

# Check if init script exists
ls -la init-db.sh
```

**Solution**:
The `init-db.sh` script should create users automatically. If it's missing:

1. **Make sure the file exists**: `init-db.sh` should be in the root directory of the repository
2. **If database already initialized**: Users might need to be created manually:
   ```bash
   docker-compose exec db psql -U seiscomp -d seiscomp <<EOF
   CREATE USER seiscomp_ro WITH PASSWORD 'seiscomp_ro';
   CREATE USER seiscomp_rw WITH PASSWORD 'seiscomp_rw';
   GRANT CONNECT ON DATABASE seiscomp TO seiscomp_ro, seiscomp_rw;
   GRANT USAGE ON SCHEMA public TO seiscomp_ro, seiscomp_rw;
   GRANT ALL PRIVILEGES ON SCHEMA public TO seiscomp_rw;
   GRANT CREATE ON SCHEMA public TO seiscomp_rw;
   EOF
   ```
3. **For fresh start**: Delete database volume and restart:
   ```bash
   docker-compose down -v
   docker-compose up -d db
   # Wait for initialization, then check users
   docker-compose exec db psql -U seiscomp -d seiscomp -c "\du"
   ```

## Common Issues (General)

### Issue 5: Config Files Preventing Initialization

**Problem**: Old config files exist, preventing `seiscomp setup` from running.

**Solution**:
```bash
# Remove config files
rm -rf config/global.cfg config/global/database.cfg

# Or set SC7_OVERWRITE_CONFIG=true
SC7_OVERWRITE_CONFIG=true docker-compose up -d scmaster
```

### Issue 6: Database Schema Not Initialized

**Problem**: Database is empty, schema not created.

**Solution**:
```bash
# Check if schema exists
docker-compose exec db psql -U seiscomp -d seiscomp -c "\dt"

# If empty, scmaster should create it on first run
# Make sure scmaster can connect and has write permissions
docker-compose logs scmaster | grep -i "schema\|init"
```

### Issue 7: Database Users Not Created (Already covered above)

**Problem**: Read-only and read-write users don't exist.

**Solution**:
```bash
# Check users
docker-compose exec db psql -U seiscomp -d seiscomp -c "\du"

# Users should be created automatically by entrypoint.sh
# If not, check logs:
docker-compose logs scmaster | grep -i "user\|create"
```

### Issue 8: SeisComP Setup Not Running

**Problem**: `seiscomp setup` isn't running because `global.cfg` exists.

**Solution**:
```bash
# Force setup to run
SC7_OVERWRITE_CONFIG=true docker-compose restart scmaster

# Or remove the file
rm -f config/global.cfg
docker-compose restart scmaster
```

## Verification Steps

After fixing, verify everything is working:

```bash
# 1. Check all services are running
docker-compose ps

# 2. Check scmaster logs for initialization
docker-compose logs scmaster | grep -E "setup|schema|initialization|database"

# 3. Verify database schema exists
docker-compose exec db psql -U seiscomp -d seiscomp -c "\dt" | head -20

# 4. Check config files exist
ls -la config/global.cfg config/global/database.cfg config/scmaster.cfg

# 5. Test GUI connection
curl -I http://localhost:6080
```

## Prevention

To avoid this issue in the future:

1. **Always use `SC7_OVERWRITE_CONFIG=true`** when starting fresh:
   ```bash
   SC7_OVERWRITE_CONFIG=true docker-compose up -d
   ```

2. **Clean volumes properly**:
   ```bash
   docker-compose down -v  # Removes volumes
   rm -rf config/*          # Removes config files
   ```

3. **Start services in order**:
   ```bash
   docker-compose up -d db        # Database first
   docker-compose up -d scmaster  # Then scmaster
   docker-compose up -d           # Then everything else
   ```

## Still Having Issues?

If you're still getting errors:

1. **Check full logs**:
   ```bash
   docker-compose logs > all_logs.txt
   ```

2. **Verify environment variables**:
   ```bash
   docker-compose exec scmaster env | grep SC7
   ```

3. **Test database connection manually**:
   ```bash
   docker-compose exec scmaster bash
   # Inside container:
   psql -h db -U seiscomp_rw -d seiscomp -c "SELECT version();"
   ```

4. **Check file permissions**:
   ```bash
   docker-compose exec scmaster ls -la /opt/seiscomp/etc/global/
   ```
