#!/usr/bin/env bash
# Run as a database role allowed to read the whole BeanLedger database.
set -euo pipefail
umask 077

: "${PGDATABASE:?Set PGDATABASE to the database to back up}"
: "${RESTIC_REPOSITORY:?Set RESTIC_REPOSITORY}"
: "${RESTIC_PASSWORD_FILE:?Set RESTIC_PASSWORD_FILE}"

# Finish the dump before handing it to restic: a failed pg_dump must not
# result in a seemingly successful but truncated off-site snapshot.
workdir=$(mktemp -d "${TMPDIR:-/tmp}/beanledger-backup.XXXXXXXX")
trap 'rm -rf -- "$workdir"' EXIT
pg_dump --format=custom --file="$workdir/beanledger.dump" -- "$PGDATABASE"
pg_restore --list "$workdir/beanledger.dump" > /dev/null
restic backup --stdin --stdin-filename beanledger.dump --tag beanledger-postgres < "$workdir/beanledger.dump"
