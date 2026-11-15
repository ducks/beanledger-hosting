#!/usr/bin/env bash
# Isolated, synthetic-only rehearsal. Never pass production credentials here.
set -euo pipefail
umask 077
: "${BEANLEDGER_DIR:?Set BEANLEDGER_DIR to the local BeanLedger checkout}"
: "${PG18_BINDIR:?Set PG18_BINDIR to the PostgreSQL 18 bin directory}"
test "$("$PG18_BINDIR/postgres" --version | awk '{print $3}' | cut -d. -f1)" = 18

workdir=$(mktemp -d "${TMPDIR:-/tmp}/beanledger-upgrade.XXXXXXXX")
container_id=''
pg_started=false
cleanup() {
  if $pg_started; then "$PG18_BINDIR/pg_ctl" -D "$workdir/pg18" -m immediate stop >/dev/null || true; fi
  if [[ -n $container_id ]]; then docker rm -f "$container_id" >/dev/null || true; fi
  rm -rf -- "$workdir"
}
trap cleanup EXIT

# Bind only to loopback with a random port; never pull an unpinned image here.
container_id=$(docker run -d --pull=never -p 127.0.0.1::5432 \
  -e POSTGRES_USER=beanledger -e POSTGRES_PASSWORD=beanledger \
  -e POSTGRES_DB=beanledger_test postgres:15-alpine)
for _ in $(seq 1 60); do
  if docker exec "$container_id" pg_isready -U beanledger -d beanledger_test >/dev/null 2>&1; then break; fi
  sleep 1
done
port=$(docker port "$container_id" 5432/tcp | sed 's/.*://')
source_url="postgresql://beanledger:beanledger@127.0.0.1:$port/beanledger_test"
export PGPASSWORD=beanledger
"$PG18_BINDIR/psql" "$source_url" -v ON_ERROR_STOP=1 -f "$BEANLEDGER_DIR/schema.sql" >/dev/null
(cd "$BEANLEDGER_DIR" && DATABASE_URL="$source_url" node scripts/migrate.js)
"$PG18_BINDIR/psql" "$source_url" -v ON_ERROR_STOP=1 <<'SQL'
INSERT INTO tenants (id, name) VALUES ('00000000-0000-0000-0000-000000000001', 'Synthetic Roastery');
INSERT INTO roast_groups (id, label, batch_type, roast_loss_pct, type, created_at, tenant_id)
VALUES ('synthetic-group', 'Synthetic Group', 'standard', 12, 'single_origin', CURRENT_DATE, '00000000-0000-0000-0000-000000000001');
INSERT INTO products (id, name, lbs, group_id, created_at, tenant_id)
VALUES ('synthetic-product', 'Synthetic Product', 1, 'synthetic-group', CURRENT_DATE, '00000000-0000-0000-0000-000000000001');
INSERT INTO orders (id, product_id, qty, production_date, tenant_id)
VALUES ('synthetic-order', 'synthetic-product', 7, '2026-10-20', '00000000-0000-0000-0000-000000000001');
SQL

# PostgreSQL 18's dump tool can read a PostgreSQL 15 server.
"$PG18_BINDIR/pg_dump" --format=custom --quote-all-identifiers --file="$workdir/beanledger.dump" "$source_url"
"$PG18_BINDIR/initdb" -D "$workdir/pg18" --auth=trust --no-locale >/dev/null
"$PG18_BINDIR/pg_ctl" -D "$workdir/pg18" -l "$workdir/postgres.log" \
  -o "-h 127.0.0.1 -p 5433 -k $workdir" start >/dev/null
pg_started=true
"$PG18_BINDIR/createuser" -h 127.0.0.1 -p 5433 -s beanledger
"$PG18_BINDIR/createdb" -h 127.0.0.1 -p 5433 -O beanledger beanledger_test
target_url='postgresql://beanledger:beanledger@127.0.0.1:5433/beanledger_test'
"$PG18_BINDIR/pg_restore" --exit-on-error --single-transaction --no-owner --no-acl --dbname "$target_url" "$workdir/beanledger.dump"
value=$("$PG18_BINDIR/psql" "$target_url" -At -v ON_ERROR_STOP=1 -c "SELECT qty FROM orders WHERE id = 'synthetic-order' AND tenant_id = '00000000-0000-0000-0000-000000000001'")
test "$value" = 7
versions=$("$PG18_BINDIR/psql" "$source_url" -At -c 'SELECT version FROM schema_migrations ORDER BY version')
test "$versions" = "$("$PG18_BINDIR/psql" "$target_url" -At -c 'SELECT version FROM schema_migrations ORDER BY version')"
printf 'Synthetic order and migration history restored from PostgreSQL 15 to 18.\n'

# The existing suite uses localhost:5433 and resets this disposable target.
# CI=1 prevents Playwright from reusing an unrelated existing web server.
(cd "$BEANLEDGER_DIR" && CI=1 pnpm exec playwright test)
