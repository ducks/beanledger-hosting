# PostgreSQL 15 to 18 rehearsal and migration

The new host configuration targets PostgreSQL 18. On 2026-11-09, a local
synthetic rehearsal initialized the current BeanLedger schema and migrations
through 015 on PostgreSQL 15, restored a custom-format PostgreSQL 18 `pg_dump`
into PostgreSQL 18, verified a synthetic order and migration history, and ran
all 22 current end-to-end tests on the restored database. The test fixtures
reset that database before each end-to-end test. This is not a test of Pond's
actual database, its older release/schema, or its collation and extensions.

## Repeat the local synthetic test

Install Docker, have `postgres:15-alpine` available locally, install PostgreSQL
18 client and server binaries, and install the BeanLedger test dependencies and
Playwright browser. The script runs disposable instances and needs free local
ports 5433 and 4173. It initializes a temporary trust-authenticated PostgreSQL
18 server on localhost:5433: run it only on a trusted local machine. It resets
that disposable database during the tests and removes its container and temp
directory afterward. It does not contact Pond. Use a checked-out BeanLedger
version you intend to test:

```sh
BEANLEDGER_DIR=/path/to/beanledger PG18_BINDIR=/path/to/postgresql18/bin \
  ./tests/upgrade-15-18.sh
```

The Docker image tag is not immutable; record or pin the actual image digest
for a formal rehearsal. The test does not establish cross-version compatibility
for every possible production dataset or extension.

## Before a real cutover

1. Inventory Pond's actual database version, schema migration history,
   extensions, locale and collation, deployed app artifact, size, ownership,
   and PostgreSQL role privileges. Check PostgreSQL 18 compatibility for each
   extension and the application. This inventory requires authorized access;
   the synthetic test did not read Pond.
2. Set up independently stored encrypted backups and verify recovery into an
   isolated scratch environment. Use PostgreSQL 18 `pg_dump` against the
   PostgreSQL 15 source, with `--format=custom --quote-all-identifiers`, and
   retain a known-good original. Secure temporary plaintext dumps and secrets.
   PostgreSQL recommends using the newer major's dump tools for upgrades.
3. Restore a copy into a new empty PostgreSQL 18 database with
   `pg_restore --exit-on-error --single-transaction --no-owner --no-acl`.
   Create and grant the intended application role separately; inspect schema,
   constraints, migration history, representative records, collation-sensitive
   behavior, and application access. Match the deployed application release
   initially; avoid automatic migrations and outbound customer mail. Record
   restore time and results without exposing customer data.
4. Rehearse the final procedure on the actual target. Agree on a maintenance
   window, stop writes to the old database, take a final verified logical dump,
   restore and validate it, then enable the new app and route traffic. Keep the
   old database and independent backup throughout the rollback window.
5. Once new writes are accepted, routing back to Pond alone loses those writes.
   Stop writes and reconcile data before rollback. PostgreSQL 18 dumps are not
   generally guaranteed to restore to 15; plan and test any reverse migration
   separately. Do not change the major version of an existing PostgreSQL data
   directory by simply changing a Nix package option.

The production migration is not performed or scheduled by this repository.
