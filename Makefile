SHELL := /bin/bash
NIX ?= nix --extra-experimental-features 'nix-command flakes'
HOST ?=
SSH ?= ssh
SSH_OPTS ?=
NIXOS_CONFIG ?= beanledger
REMOTE_DIR ?= beanledger-hosting

# Workstation-specific target and SSH settings stay outside Git.
-include deploy.local.mk
export VERSION
export HOST SSH SSH_OPTS NIXOS_CONFIG REMOTE_DIR

.PHONY: help update-release check build deploy status require-host
help:
	@echo 'make update-release [VERSION=2026.11.28.0]  Pin a published release (latest by default)'
	@echo 'make check                                Evaluate host and build the pinned app'
	@echo 'make build                                Build the complete NixOS host'
	@echo 'make deploy                               Push main, pull on the VPS, rebuild and activate'
	@echo 'make status                               Inspect remote services'
	@echo 'Configure HOST in deploy.local.mk or pass HOST=your-ssh-alias.'
update-release:
	python3 scripts/update-release.py --version "$$VERSION"
check:
	$(NIX) flake check --no-build
	$(NIX) build .#beanledger-release --no-link
build:
	$(NIX) build .#nixosConfigurations.$(NIXOS_CONFIG).config.system.build.toplevel --out-link result
require-host:
	@test -n "$(strip $(HOST))" || { echo "Set HOST in deploy.local.mk or pass HOST=your-ssh-alias." >&2; exit 1; }
deploy: require-host
	bash scripts/deploy.sh
status: require-host
	$(SSH) $(SSH_OPTS) "$(HOST)" 'systemctl --no-pager status beanledger postgresql caddy; systemctl --failed --no-legend'
