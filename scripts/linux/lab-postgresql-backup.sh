#!/usr/bin/env bash

# Creates backups with restrictive permissions.
# Publishes the backup only after archive validation.
# Removes incomplete temporary files on failure.
# Retains the seven newest successful backups.
# Does not modify labdb.

set -euo pipefail

BACKUP_DIR="/var/backups/postgresql"
DATABASE="labdb"
RETENTION=7

TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
BACKUP_FILE="${BACKUP_DIR}/${DATABASE}-${TIMESTAMP}.dump"
TEMP_FILE="${BACKUP_FILE}.tmp"

umask 077

mkdir -p "$BACKUP_DIR"

cleanup() {
    rm -f -- "$TEMP_FILE"
}
trap cleanup EXIT

# Create a consistent PostgreSQL custom-format backup.
pg_dump \
    --dbname="$DATABASE" \
    --format=custom \
    --file="$TEMP_FILE"

# Verify that the archive is readable but does not replace the restore test.
pg_restore --list "$TEMP_FILE" >/dev/null

# Publish only after successful verification.
mv -- "$TEMP_FILE" "$BACKUP_FILE"

# Keep the seven most recent successful backups.
mapfile -t OLD_BACKUPS < <(
    find "$BACKUP_DIR" -maxdepth 1 -type f \
        -name "${DATABASE}-*.dump" \
        -printf '%f\n' |
    sort -r |
    tail -n +$((RETENTION + 1))
)

for file in "${OLD_BACKUPS[@]}"; do
    rm -f -- "${BACKUP_DIR}/${file}"
done

logger -t lab-postgresql-backup \
    "PostgreSQL backup completed successfully: ${BACKUP_FILE}"
