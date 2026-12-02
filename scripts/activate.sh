#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=${1:-beanledger}
[[ $configuration =~ ^[a-zA-Z0-9_-]+$ ]] || exit 1
test -z "$(git status --porcelain)"
previous=$(readlink -f /nix/var/nix/profiles/system)
printf 'Previous system (rollback reference): %s\n' "$previous"
sudo -n nixos-rebuild build --flake ".#$configuration"
sudo -n nixos-rebuild switch --flake ".#$configuration"
systemctl is-active beanledger postgresql caddy
curl --fail --silent --show-error --retry 15 --retry-delay 2 --retry-connrefused --retry-max-time 40 --output /dev/null http://127.0.0.1:3000/login
printf 'Activated hosting revision %s\n' "$(git rev-parse HEAD)"
