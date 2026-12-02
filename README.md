# BeanLedger dedicated VPS hosting

**Current setup:** the DigitalOcean host is installed. See [DEPLOYMENT.md](DEPLOYMENT.md)
for its configuration, release-update Make targets, rehearsal state, and cutover order.
`make deploy` pushes clean main and pulls/rebuilds it in `~/beanledger-hosting`
on the VPS, matching the Pond deployment workflow.
The notes below are the original planning baseline; the deployment document
supersedes their undecided host details and older release sequence.

Move the hosted BeanLedger service from Pond to its own NixOS VPS. DigitalOcean
is a candidate, but the provider, size, region, and provisioning method are not
chosen. This directory contains a plan, NixOS module, and evaluation-only host;
it does not provision a server, change DNS, deploy code, or migrate data.

## Configuration status

`modules/beanledger.nix` defines PostgreSQL 18, a loopback-only application,
Caddy, and an optional Restic backup timer. `host.example.nix` illustrates
host-specific configuration; it is not an installable host. The flake pins
nixpkgs (currently an unstable revision, which must be reviewed before a
production release). Its `evaluation` configuration uses fake hardware and an
empty application release and must never be deployed.

After selecting a VPS, generate its hardware configuration, define its
bootloader, networking, SSH administrator and keys, and choose a reviewed,
pinned BeanLedger release. Provide the mail environment file and (if backups
are enabled) the Restic environment and password files outside Git and the
Nix store. The systemd mail environment file must contain only mail settings;
it can otherwise override service environment variables. Systemd reads the
root-only Restic password via `LoadCredential` for the postgres backup user.

The module creates an empty database if absent, but does not initialize the
base schema. Like Pond, it runs the pinned release's migrations before each app
start and prevents startup if migration fails. `startOnBoot` defaults to false:
prepare or restore the database and check its migration history before starting
the app and enabling automatic startup. Backup scheduling defaults to disabled;
initialize the selected repository, provision secrets, and test upload and
restore before enabling it. The timer reports failures through systemd but no
remote alerting or automatic pruning has been configured. Caddy will attempt
TLS for the configured domain once enabled; use a rehearsal hostname until
cutover. Never point a test configuration at the live database.

To evaluate the synthetic configuration without deploying (use `path:$PWD`
until this directory is initialized as a Git repository):

```sh
nix --extra-experimental-features 'nix-command flakes' flake check --no-build "path:$PWD"
```

## Starting point

- `beanledger.coffee` currently routes through Pond's Caddy to the BeanLedger
  service. Pond's checked-in Nix configuration pins release `v2026.08.04.1`.
- A read-only check on 2026-11-08 found the BeanLedger, PostgreSQL, and Caddy
  services active; PostgreSQL was 15.18, the database was about 12 MB, and the
  latest recorded migration was `013_add_packaging_inventory`.
- A local PostgreSQL dump timer is active. Its latest dump was written on
  2026-11-08 at 02:30 UTC; successful creation is not a restore test. The
  off-site restic timer exists but recent runs failed because its environment
  file is missing. Its repository, environment, and password files were absent.
  **Do not count Pond as having a working off-site backup yet.**
- Newer application work exists locally, including account changes through
  migration 015 and an unmerged hardening branch. The new host must not apply
  those migrations to the existing database as an accidental side effect of
  moving it.

## Hosting decision

Target a dedicated x86-64 NixOS VPS running the application, PostgreSQL, and
Caddy on one machine. Start by comparing a shared-CPU plan with at least 2 GB
RAM to a 4 GB plan; include disk, backup storage, transfer, snapshots, and taxes
in the comparison. The old application memory and database measurements are
only a starting point, not a capacity test. Leave room for PostgreSQL growth,
Nix generations, builds, application logs, and the current plus previous dumps.
Set disk and memory alerts and test how much headroom a rebuild needs. Final
provider, size, cost, region, and recovery objectives remain decisions.

If using DigitalOcean, verify the NixOS image and provisioning approach before
purchasing or cutover. DigitalOcean supports qualifying custom images but
requires a compatible boot format and cloud initialization; custom images
must use BIOS rather than UEFI, obtain networking through DHCP, and include SSH
access. Confirm the chosen NixOS image actually meets those requirements and
that console recovery works. See [DigitalOcean's custom-image requirements](https://docs.digitalocean.com/products/custom-images/how-to/upload/)
and [limitations](https://docs.digitalocean.com/products/custom-images/details/limits/).
Do not assume a stock image, device name, bootloader, address, or hardware
configuration. Generate the host's hardware configuration on the chosen VPS.

## Intended host layout

The eventual `beanledger-hosting` repository should describe this one host:

- `configuration.nix` and the VPS-generated `hardware-configuration.nix` for
  NixOS, networking, boot, time, SSH, firewall, and a pinned NixOS source.
- A BeanLedger service module, running as its own unprivileged user. Bind the
  Node listener to `127.0.0.1`, with Caddy as the only public HTTP entry point.
- PostgreSQL 18 on the same machine with a dedicated database and
  peer-authenticated application role. Rehearse the upgrade from Pond's
  PostgreSQL 15 separately using [UPGRADE-15-18.md](UPGRADE-15-18.md).
- Caddy for HTTPS and the `beanledger.coffee` virtual host. Configure client-IP
  forwarding only after verifying the proxy overwrites untrusted incoming
  headers, the Node listener cannot be reached directly, and rate limits use
  the intended client address.
- A root-owned systemd environment file outside the Nix store and Git for
  Mailgun SMTP settings. The app's hardening branch requires `MAIL_TRANSPORT`,
  `SMTP_URL`, `MAIL_FROM`, and a public HTTPS `ORIGIN`; these settings are not
  yet configured in the checked-in Pond service. Avoid secrets in Nix source,
  build output, shell history, or committed files. Verify mail delivery for
  signup, verification, invitations, and password reset before relying on it.
- Key-only SSH, a tested recovery path, the NixOS firewall, limited public ports,
  and monitoring for availability, backup failure, disk space, and certificate
  renewal. Select an alert destination and operator before declaring these done.

Pin an existing, reproducible application release and its hash. Do not use the
latest branch or an uncommitted build for the migration. The existing release
archive contains the app, schema, and migrations. A new application release
and the account-hardening branch require their own review and release step.
The current service executes migrations before startup; gate or disable that
behavior during the move and rehearsal so schema upgrades are deliberate.
For a fresh install, the base `schema.sql` and migrations have distinct roles;
for a restored database, do **not** initialize `schema.sql` over the restored
data. Verify migration tracking before starting any migration.

## Backup and recovery before migration

See [BACKUP-RESTORE.md](BACKUP-RESTORE.md) for the proposed off-site backup
procedure, restore drill, retention, and operational requirements. Nothing in
that procedure has been enabled on Pond or on a future VPS.

1. Configure an encrypted off-site PostgreSQL backup for the existing Pond
   database, with credentials and repository location stored outside Git.
   Choose a backend, retention, alerting, and a recovery point objective.
2. Restore a backup into a separate scratch database or host and verify schema,
   migration version, representative tenant data, and application access. Keep
   customer data private. Record the restore result and recovery time.
3. Configure independent off-site backups for the new VPS before accepting
   customers. Verify the new host's restore procedure too. Local dumps are
   useful for recovery but do not protect against loss of the VPS.
4. Establish retention for dumps, logs, and Nix generations; monitor free disk.
   Do not rely on unlimited local snapshots. The existing PostgreSQL backup module
   keeps a current and previous local dump plus an in-progress file.

## Rehearsal and cutover

1. Provision the new host without changing the production hostname. Verify SSH,
   console recovery, firewall, NixOS rebuild and rollback, Caddy, and PostgreSQL.
2. Restore a **copy** of a verified Pond dump into an isolated database on the
   new host. Confirm roles, ownership, migration history, and application data.
   Run the same deployed application release and verify it against that copy;
   prevent accidental mail to customers during rehearsal.
3. Test the app through a separate temporary hostname, including tenant
   isolation, signup and recovery, CSV import, roast-day planning, and HTTPS.
   Verify real Mailgun delivery separately with an authorized test recipient.
   Confirm the app is reachable only through Caddy and that client-IP handling
   cannot be spoofed through the public proxy.
4. Agree on a maintenance window. Stop or otherwise block writes on Pond,
   take a final consistent PostgreSQL dump, restore it on the new host, and
   verify the restore before routing customer traffic. Preserve the original
   data and capture the exact source version and cutover timestamps.
5. Update only the necessary `beanledger.coffee` DNS records after validation;
   check both A and AAAA records and keep email-related DNS intact. Watch DNS,
   TLS, application errors, PostgreSQL, disk, and backup status. Retain the old
   host through the agreed rollback window.
6. After migration is stable and recoverable, separately review, back up, and
   deploy any newer release and pending database migrations.

Before writes reach the new host, rollback can route traffic back to Pond. Once
new writes are accepted, reverting DNS alone would lose or split those writes;
stop writes and reconcile or restore the new host's data before routing back.
An application rollback after a schema migration may also require a tested data
restore, not just an older binary.

## Decisions and work still needed

- Choose provider, plan, region, NixOS version, SSH keys, recovery method, and
  the actual host hardware/network configuration.
- Decide backup backend, retention, alerts, recovery objectives, and perform a
  restore drill. Resolve Pond's currently failing off-site backup first.
- Set up and verify a Mailgun sending domain, SMTP credentials, and secret
  installation method. No API keys or SMTP passwords belong in this repository.
- Verify the exact deployed source artifact and current schema immediately
  before the migration; the observations above are a snapshot, not a guarantee.
- Decide who can sign up during the initial hosted rollout and how customer
  support and operational alerts will work.
- Implement and test the specific NixOS configuration only after the host and
  provisioning details are selected. Do not point the production domain at the
  new VPS until the rehearsal and final restore are complete.
