# Volume Mount Strategy

This document explains the volume mount requirements for each SeisComP service.

## Volume Types

### 1. Configuration Volume: `./config:/opt/seiscomp/etc`

**Purpose**: SeisComP configuration files

**Mount Type**: Read-Write (for all services)

**Why Read-Write for All Services?**
- `entrypoint.sh` generates configuration files at container startup
- Services may write temporary config files during initialization
- Some services (like `scmaster`) may update config during runtime
- Making it read-only could cause initialization failures

**Services That Need It**: ALL SeisComP services

### 2. Data Volume: `./data:/opt/seiscomp/data`

**Purpose**: SeisComP data directory (archives, maps, station data, etc.)

**Mount Type**: Read-Write (for all services)

**Why Read-Write for All Services?**
- Services may write logs, temporary files, or cache to data directory
- Some services (like `scimport`) need write access to import data
- GUI applications (in `novnc`) may write user preferences or cache
- Processing services may write intermediate results
- Making it read-only could cause runtime failures

**Services That Need It**: ALL SeisComP services

### 3. Database Volume: `./db/data:/var/lib/postgresql/data`

**Purpose**: PostgreSQL database files

**Mount Type**: Read-Write

**Services That Need It**: Only `db` service

### 4. Runtime Directory: `/opt/seiscomp/var` (NOT mounted)

**Purpose**: Logs, runtime files, temporary data

**Mount Type**: Container-local (ephemeral)

**Why Not Mounted?**
- Logs are ephemeral and don't need persistence
- Runtime files are service-specific and don't need sharing
- Mounting would create conflicts between services writing to the same files
- Each service has its own container with its own `/opt/seiscomp/var`

## Current Mount Strategy

**All SeisComP services mount:**
```yaml
volumes:
  - ./config:/opt/seiscomp/etc      # Configuration (read-write)
  - ./data:/opt/seiscomp/data       # Data directory (read-write)
```

**Rationale:**
1. **Simplicity**: Same mount pattern for all services reduces complexity
2. **Safety**: Read-write access prevents permission errors during initialization
3. **Flexibility**: Services can write temporary files, cache, or logs as needed
4. **Consistency**: All services have the same access pattern, making troubleshooting easier

## Could We Optimize?

### Option 1: Read-Only Config for Some Services

**Pros:**
- Better security (services can't modify config)
- Prevents accidental config corruption

**Cons:**
- `entrypoint.sh` writes config at startup (would fail)
- Services may write temporary config files during initialization
- Adds complexity (different mount types per service)
- Risk of runtime failures if services try to write

**Verdict**: Not recommended - would break initialization

### Option 2: Read-Only Data for Processing Services

**Pros:**
- Better security (processing services can't modify data)
- Prevents accidental data corruption

**Cons:**
- Services may write temporary files or cache to data directory
- Some processing services may write intermediate results
- Adds complexity (different mount types per service)
- Risk of runtime failures if services try to write

**Verdict**: Not recommended - could cause runtime failures

### Option 3: Only Mount Data on Services That Need It

**Pros:**
- Minimal mounts (only where needed)
- Better security isolation

**Cons:**
- Hard to determine which services actually need data access
- Services may fail if they try to access data unexpectedly
- Adds complexity (different mounts per service)
- Risk of runtime failures

**Verdict**: Not recommended - too risky, minimal benefit

## Recommendation

**Keep the current strategy**: Mount both `config` and `data` as read-write on all services.

**Reasons:**
1. ✅ Works reliably (no permission errors)
2. ✅ Simple and consistent (easy to understand and maintain)
3. ✅ Flexible (services can write as needed)
4. ✅ Safe (all services have proper access)
5. ✅ No performance impact (bind mounts are fast)

**Security Considerations:**
- Config and data directories are on the host filesystem
- Use proper file permissions on host directories
- Use Docker user namespaces if needed
- Monitor file changes if security is a concern

## Alternative: Named Volumes

If you want better isolation, you could use named volumes instead of bind mounts:

```yaml
volumes:
  - seiscomp-config:/opt/seiscomp/etc
  - seiscomp-data:/opt/seiscomp/data
```

**Pros:**
- Better isolation from host
- Docker manages permissions
- Can use volume drivers for backups

**Cons:**
- Harder to edit config files from host
- Harder to access data from host
- More complex setup

**Verdict**: Bind mounts are better for development and configuration management

## Summary

**Current Approach**: ✅ Mount `config` and `data` as read-write on all services

**Why**: Simplicity, reliability, and flexibility outweigh the minimal security benefit of read-only mounts

**When to Change**: Only if you have specific security requirements or performance issues
