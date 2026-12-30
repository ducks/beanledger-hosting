# BeanLedger on DigitalOcean

## Host

- Droplet: 624319176, named beanledger, SFO3.
- IPv4: 143.198.96.75; IPv6: 2604:a880:4:1d0:0:3:f1a3:8000.
- Plan: 2 vCPU, 4 GiB RAM, 80 GiB disk, $24/month before tax.
- NixOS 26.11, pinned in flake.lock. Review before support ends on 2027-06-30. Keep system.stateVersion at 26.05.
- Disk: /dev/vda, BIOS GRUB, ext4 root and 2 GiB swap.
- Test hostname: dev.beanledger.coffee. Production remains on Pond.
- SSH: urho only, public-key authentication; root SSH and passwords are disabled.
  urho has passwordless sudo and is a trusted Nix administrator.
- PostgreSQL 18 is local only. Caddy exposes HTTP/HTTPS.

Caddy is the sole public proxy. Keep Node on loopback and leave Caddy’s
default handling of incoming forwarding headers in place. The app uses the
rightmost address in `X-Forwarded-For` (`XFF_DEPTH=1`) for account rate limits.
Revisit both Caddy’s trusted proxies and the adapter depth before adding a
CDN or load balancer. Keep these settings out of the mail environment file.
- Source: hosts/beanledger/, with hardware configuration generated on the droplet.

## Release workflow

Inspired by pond-nix/scripts/update-service.sh. Run from this repository on the workstation:

Copy `deploy.local.mk.example` to `deploy.local.mk` and set `HOST` to your
workstation's SSH alias. The local file is ignored by Git. `SSH_OPTS` applies to
SSH access; `NIXOS_CONFIG` selects the flake
host configuration (default `beanledger`). Command-line Make variables override
the local file. Remote commands refuse to run without `HOST`; checks and builds
do not need a deployment target.

```sh
make update-release                         # latest published stable GitHub release
make update-release VERSION=2026.11.28.0     # explicit release
make check                                  # evaluate and verify unpacked artifact hash
git diff -- release.json
make deploy                                 # push main, pull on VPS, rebuild there
make status
```

Requires Nix, gh, Python 3, Make, and SSH access. release.json pins the exact URL
and unpacked Nix hash; it is not a floating latest URL. Nix verifies the archive
against the pin during builds. Updating the pin alone does not deploy anything.
Commit configuration changes and merge into a clean local `main` before running
`make deploy`. It pushes main to GitHub, fetches and fast-forwards main in
`~/beanledger-hosting` on the VPS, verifies the exact commit, then runs
`scripts/activate.sh` there. Dirty checkouts and revision mismatches stop deployment.
Activation runs `nixos-rebuild build --flake .#beanledger`, then
`nixos-rebuild switch --flake .#beanledger`, and checks services and loopback HTTP.
The VPS downloads the pinned application artifact and builds its NixOS system;
no source files or locally built system closure are copied from the workstation.
`make check` and `make build` remain optional local checks. Before each application start, systemd runs the
pinned release's `scripts/migrate.js` as the beanledger user, matching Pond.
Pending migrations must succeed before the application starts; already applied
migrations are skipped. Deployment does not import data.

## Server checkout

The public repository is https://github.com/ducks/beanledger-hosting. Bootstrap
once as the SSH administrator on the VPS:

```sh
git clone https://github.com/ducks/beanledger-hosting.git ~/beanledger-hosting
```

Public HTTPS pulls need no deploy key or GitHub credentials. `REMOTE_DIR` defaults
to `beanledger-hosting`, relative to the SSH user's home; override it in the ignored
`deploy.local.mk` if needed. Host and SSH settings remain local. Application and
backup credentials stay outside Git and the Nix store.

For manual activation from the server checkout, pull main with `git pull --ff-only`
and run `bash scripts/activate.sh`. The script prints the previous system store path
as a rollback reference; system rollback does not reverse database migrations.

## Latest dev update

On 2026-12-02, deployed `v2026.12.02.0` through the server Git checkout and
remote NixOS build. The running package reports `2026.12.02.0`; migration
`020_weight_reviews` applied automatically at startup. BeanLedger, PostgreSQL,
and Caddy are active; loopback and public HTTPS `/login` returned 200.
Activation retries the loopback check briefly while Node starts listening.
The previous system was
`/nix/store/2qy8a40rrrg8p0xr49686j2i1a8g4nv8-nixos-system-beanledger-26.05.20261124.5b31ff9`;
the updated system is
`/nix/store/k2b76fxc8rgka0gmg3l93a4ggmfkbldm-nixos-system-beanledger-26.05.20261124.5b31ff9`.
Production remains on Pond; no pre-update backup is required for the disposable
dev database.

## Basic hardening

Only TCP 22/80/443 are allowed inbound by the NixOS firewall (plus normal ICMP).
PostgreSQL, Node and Caddy's admin API bind locally.
SSH accepts only urho with keys; root/password/keyboard-interactive login and
X11 forwarding are disabled. Fail2ban watches sshd: five failures, one-hour ban.
Forwarded/source-routed packet and redirect settings are restricted.
BeanLedger runs as its own system user with no new privileges, a read-only system,
private temporary storage, protected home directories, and no capabilities.
Logs are capped at 256 MiB; weekly Nix garbage collection retains 30 days.

These are baseline controls, not a claim of completed production readiness.
Security updates require updating the pinned NixOS input, checking, and deploying;
unattended flake changes are not enabled. Off-site backups, alerting, real mail,
and console recovery testing remain production prerequisites.

## Rehearsal data and mail

The November 28 rehearsal uses a consistent custom-format pg_dump from Pond
(PostgreSQL 15.18), restored with PostgreSQL 18 pg_restore into an empty database,
using --single-transaction --exit-on-error --no-owner --no-acl --role=beanledger.
This rehearsal used the source-version dump utility, rather than the newer
client recommended in UPGRADE-15-18.md. The restore succeeded.

The original private dump is outside Git on the workstation:
~/.local/state/beanledger-migration/2026-11-28/pond.dump
and on the new server at /root/beanledger-pond-20261128.dump (mode 0600).
SHA256: 978c61f94205efd6c8a39a6a5e3c16fd59cb567e1e943c35c76fe8ad64e68f70

Pond was running during this rehearsal dump; this is NOT a final cutover snapshot.
Migrations 014 through 017 were applied successfully on the restored copy.
The app now starts on boot and serves the dev hostname over verified HTTPS.
The pre-migration PostgreSQL 18 dump is /root/beanledger-before-migrations-20261128.dump.
Production may have newer writes. Test data must not be merged back into production.

### Dev transactional mail

Dev serves active workspaces. Before switching from Mailpit, verify the sender
in SMTP2GO and create a dedicated SMTP user. Run this from the workstation
using the beanledger-dev SSH alias.

```sh
python3 scripts/install-dev-mail.py
```

The installer prompts for the sender address, SMTP username and hidden password.
It checks authentication over required STARTTLS on mail.smtp2go.com port 2525
from the current app release. Only a successful check replaces the root-only
/etc/beanledger/mail.env file. The previous file, if present, is retained as
mail.env.previous in the same directory. Keep both files out of Git and Nix.
The host sets ORIGIN from the dev domain for links in transactional messages.

Install credentials before deploying this configuration. Deployment restarts
BeanLedger and removes the Mailpit service. Previously captured mail stays
private and is never forwarded. For later credential rotations, restart
beanledger.service after installing the replacement. Check service health
and verify delivery with an approved test recipient. Check the link hostname
without sharing any login tokens. SMTP authentication alone cannot verify delivery.

For a failed rotation, restore the previous credential file as root with mode
0600 and restart the service. To revert the initial switch, restore the previous
host configuration and redeploy. Mailpit then captures new messages locally.

## Migration and cutover order

1. Restore the old database into an empty destination.
2. Verify source migration history and restored records.
3. For production cutover, back up the restored state before startup. The
   disposable dev database does not require a pre-update backup.
4. Enable the app; startup applies pending migrations. Verify migration success
   and test at dev.beanledger.coffee.
5. Before cutover, stop production writes, take a fresh consistent dump, restore
   and migrate it again. Discard the rehearsal dataset.
6. Configure and verify production SMTP, off-site backups, restore recovery,
   monitoring/alerts, and the production domain/origin before opening traffic.
7. Switch production DNS after validation. Keep Pond and its database for rollback.
   Once the new host accepts writes, a DNS-only rollback is not data-safe.

Application startup runs pending migrations automatically, before serving traffic.
Inspect `journalctl -u beanledger` and `schema_migrations` after deployment.
A failed migration prevents application startup. The original source dump
is retained for recovery; Nix generation rollback alone cannot undo schema changes.
Off-site backup scheduling is not enabled yet. The workstation copy is private
but is not an automated encrypted backup service.

## Rebuild and recovery

NixOS was installed from the fresh Ubuntu droplet using the pinned installer:

```sh
nix run .#installer -- --flake .#beanledger --target-host root@143.198.96.75 \
  --copy-host-keys --generate-hardware-config nixos-generate-config \
  ./hosts/beanledger/hardware-configuration.nix
```

That command reformats /dev/vda: it is an installation record, not an update command.
Use make deploy for updates. SSH host keys were preserved during installation.
Serial console parameters are configured; DigitalOcean console/recovery access
still needs an operator drill before production cutover.
