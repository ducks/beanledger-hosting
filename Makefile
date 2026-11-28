SHELL := /bin/bash
NIX := nix --extra-experimental-features 'nix-command flakes'
HOST := urho@143.198.96.75
export VERSION

.PHONY: help update-release check build deploy status
help:
	@echo 'make update-release [VERSION=2026.11.28.0]  Pin a published release (latest by default)'
	@echo 'make check                                Evaluate host and build the pinned app'
	@echo 'make build                                Build the complete NixOS host'
	@echo 'make deploy                               Copy and activate the built host'
	@echo 'make status                               Inspect remote services'
update-release:
	python3 scripts/update-release.py --version "$$VERSION"
check:
	$(NIX) flake check --no-build
	$(NIX) build .#beanledger-release --no-link
build:
	$(NIX) build .#nixosConfigurations.beanledger.config.system.build.toplevel --out-link result
deploy: build
	$(NIX) copy --to 'ssh://$(HOST)' "$$(readlink -f result)"
	ssh $(HOST) 'sudo -n nix-env -p /nix/var/nix/profiles/system --set '"$$(readlink -f result)"' && sudo -n '"$$(readlink -f result)"'/bin/switch-to-configuration switch'
status:
	ssh $(HOST) 'systemctl --no-pager status beanledger postgresql caddy; systemctl --failed --no-legend'
