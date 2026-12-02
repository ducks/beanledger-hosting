#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${HOST:?Set HOST in deploy.local.mk or the environment}"
: "${NIXOS_CONFIG:=beanledger}"
: "${REMOTE_DIR:=beanledger-hosting}"
[[ $REMOTE_DIR =~ ^[a-zA-Z0-9._/-]+$ && $REMOTE_DIR != /* && $REMOTE_DIR != *..* ]] || { echo 'REMOTE_DIR must be a relative path beneath the remote home.' >&2; exit 1; }
[[ $NIXOS_CONFIG =~ ^[a-zA-Z0-9_-]+$ ]] || exit 1
[[ $(git branch --show-current) == main ]] || { echo 'Deploy from main after merging the feature branch.' >&2; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo 'Commit changes before deployment.' >&2; exit 1; }
revision=$(git rev-parse HEAD)
read -r -a ssh_options <<< "${SSH_OPTS:-}"
git push origin main
printf -v remote_command 'bash -s -- %q %q %q' "$REMOTE_DIR" "$revision" "$NIXOS_CONFIG"
"${SSH:-ssh}" "${ssh_options[@]}" "$HOST" "$remote_command" <<'REMOTE'
set -euo pipefail
cd "$HOME/$1"
test -z "$(git status --porcelain)"
git fetch origin
git checkout main
git merge --ff-only origin/main
test "$(git rev-parse HEAD)" = "$2"
bash scripts/activate.sh "$3"
REMOTE
