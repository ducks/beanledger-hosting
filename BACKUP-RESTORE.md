# BeanLedger database backup and restore

This is a preparation for the future host, not an enabled backup. A local dump
on the same VPS does not protect against losing the VPS. Use a private off-site
Restic repository; it encrypts snapshots before uploading them. Keep the
repository password and storage credentials separately backed up outside the
VPS and Git: without the password, the snapshots cannot be recovered.

## Proposed operating policy

- Back up daily and before schema changes. A daily schedule permits up to a
  day's data loss, plus any time during which backups fail; choose a stricter
  recovery point before accepting customers if that is unacceptable.
- Start with 7 daily, 4 weekly, and 6 monthly snapshots, subject to an agreed
  retention and cost policy. Review `restic forget --dry-run` output before
  enabling pruning; set up failure and stale-backup alerts first. Configure a
  bucket lifecycle that does not delete restic's live repository objects.
- Set alerts for failed or missing backups and low VPS and bucket capacity.
  Perform a restore drill after setup and regularly thereafter. A successful
  upload or `restic check` alone does not prove the application can recover.
- Store the encryption password offline and use narrowly scoped bucket keys.
  Consider a separate immutable or offline copy: a compromised server with
  delete access to the bucket can destroy its own backups.

## Set up (once a provider and host are selected)

1. Create a private bucket and credentials restricted to that bucket. Select a
   region and verify costs. Store secrets in a root-only environment file and
   a root-only Restic password file outside the Nix store, Git, and backups.
   Use Restic's documented backend variables, for example its S3-compatible
   `RESTIC_REPOSITORY`, `AWS_ACCESS_KEY_ID`, and `AWS_SECRET_ACCESS_KEY`.
2. Install Restic and PostgreSQL client tools. Use a `pg_dump` version at least
   as new as the source PostgreSQL server and verify restore compatibility.
   Configure database authentication without placing a password in a command
   line or shell history. Set `PGDATABASE` to BeanLedger's database and
   `RESTIC_PASSWORD_FILE` to the password file. Export the necessary variables.
3. Initialize the new repository with `restic init`; never reinitialize an
   existing repository as a substitute for recovering its password. Run
   `./backup-postgres.sh` as a role able to read the entire database. The script
   writes a temporary, private plaintext dump on disk before uploading; ensure
   adequate space, restricted access, and encrypted local storage as needed.
   Normal exit removes it, but a crash or kill can leave a temporary directory.
4. Inspect `restic snapshots --tag beanledger-postgres` and run `restic check`.
   Configure a systemd timer only after selecting secret management, schedule,
   and alerting. Verify that the timer actually runs and failures reach an
   operator; the script intentionally does not delete snapshots automatically.

This is a logical dump of one database. PostgreSQL cluster roles and global
settings, external secrets, infrastructure configuration, and any future
files stored outside PostgreSQL require separate recovery plans.

## Restore drill

Perform this on an isolated host or scratch PostgreSQL instance, never against
the running production database. Prevent application access and outbound mail.
For a cross-version migration, follow [UPGRADE-15-18.md](UPGRADE-15-18.md).

1. Configure read access and the password from independently stored secrets.
   Inspect `restic snapshots --tag beanledger-postgres` and select a snapshot
   ID explicitly. Restore its archive to a private working directory:

   ```sh
   umask 077
   restic dump SNAPSHOT_ID beanledger.dump > beanledger.dump
   pg_restore --list beanledger.dump
   ```

2. Create a **new, empty scratch database** using a suitable restore role. Do
   not reuse a database containing data. Restore without source ownership or
   grants, with errors causing a rollback:

   ```sh
   pg_restore --exit-on-error --single-transaction --no-owner --no-acl \
     --dbname SCRATCH_DATABASE beanledger.dump
   ```

   Recreate appropriate roles and privileges separately. A logical archive
   is executable SQL from the backup source: restore only trusted backups.
3. Check migration history, expected tables and representative data without
   publishing customer information. Run the matching application release
   against the scratch database with mail disabled, and check tenant isolation
   and core workflows. Record snapshot time, restore time, app version, result,
   and any missing prerequisites; then securely remove the scratch copy.

Do not run the base schema on top of a restored database. Before a real
cutover, stop writes, take and verify a final dump, and follow the migration
plan in README.md. Keep the original until recovery and rollback are confirmed.
