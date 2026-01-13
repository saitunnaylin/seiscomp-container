#!/bin/bash
# Database initialization script for SeisComP
# This script runs automatically when PostgreSQL container first starts
# It creates the read-only and read-write database users

set -e

echo "=========================================="
echo "SeisComP Database Initialization"
echo "=========================================="

# Get environment variables (passed from docker-compose.yml)
SC7_DB_USER_READ="${SC7_DB_USER_READ:-seiscomp_ro}"
SC7_DB_PASS_READ="${SC7_DB_PASS_READ:-seiscomp_ro}"
SC7_DB_USER_WRITE="${SC7_DB_USER_WRITE:-seiscomp_rw}"
SC7_DB_PASS_WRITE="${SC7_DB_PASS_WRITE:-seiscomp_rw}"
POSTGRES_DB="${POSTGRES_DB:-seiscomp}"

echo "Creating SeisComP database users..."
echo "Read-only user: ${SC7_DB_USER_READ}"
echo "Read-write user: ${SC7_DB_USER_WRITE}"

# Create read-only user
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Create read-only user
    DO \$\$
    BEGIN
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '${SC7_DB_USER_READ}') THEN
            CREATE USER ${SC7_DB_USER_READ} WITH PASSWORD '${SC7_DB_PASS_READ}';
            RAISE NOTICE 'Created read-only user: ${SC7_DB_USER_READ}';
        ELSE
            RAISE NOTICE 'Read-only user ${SC7_DB_USER_READ} already exists';
        END IF;
    END
    \$\$;

    -- Grant basic permissions to read-only user
    GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${SC7_DB_USER_READ};
    GRANT USAGE ON SCHEMA public TO ${SC7_DB_USER_READ};
    -- SELECT permissions will be granted after schema is created by scmaster
EOSQL

# Create read-write user
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
    -- Create read-write user
    DO \$\$
    BEGIN
        IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '${SC7_DB_USER_WRITE}') THEN
            CREATE USER ${SC7_DB_USER_WRITE} WITH PASSWORD '${SC7_DB_PASS_WRITE}';
            RAISE NOTICE 'Created read-write user: ${SC7_DB_USER_WRITE}';
        ELSE
            RAISE NOTICE 'Read-write user ${SC7_DB_USER_WRITE} already exists';
        END IF;
    END
    \$\$;

    -- Grant permissions to read-write user
    GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${SC7_DB_USER_WRITE};
    GRANT ALL PRIVILEGES ON DATABASE ${POSTGRES_DB} TO ${SC7_DB_USER_WRITE};
    GRANT ALL PRIVILEGES ON SCHEMA public TO ${SC7_DB_USER_WRITE};
    GRANT CREATE ON SCHEMA public TO ${SC7_DB_USER_WRITE};
    -- Table permissions will be granted after schema is created by scmaster
EOSQL

echo "=========================================="
echo "Database users created successfully!"
echo "=========================================="
echo "Read-only user: ${SC7_DB_USER_READ}"
echo "Read-write user: ${SC7_DB_USER_WRITE}"
echo ""
echo "Note: Database schema will be created by scmaster on first run"
echo "=========================================="
