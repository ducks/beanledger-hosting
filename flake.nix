{
  description = "BeanLedger NixOS hosting modules";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  inputs.disko.url = "github:nix-community/disko";
  inputs.disko.inputs.nixpkgs.follows = "nixpkgs";
  inputs.nixos-anywhere.url = "github:nix-community/nixos-anywhere";

  outputs = { self, nixpkgs, disko, nixos-anywhere }: {
    packages.x86_64-linux.beanledger-release = import ./release.nix { pkgs = nixpkgs.legacyPackages.x86_64-linux; };
    packages.x86_64-linux.installer = nixos-anywhere.packages.x86_64-linux.default;
    nixosConfigurations.beanledger = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [ disko.nixosModules.disko ./hosts/beanledger ];
    };
    nixosModules.beanledger = import ./modules/beanledger.nix;
    # This synthetic configuration exists for evaluation only. It has no real
    # hardware, credentials, app release, or administrator and is not a host.
    nixosConfigurations.evaluation = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [ self.nixosModules.beanledger ./tests/evaluation.nix ];
    };
    checks.x86_64-linux.configuration =
      let
        c = self.nixosConfigurations.evaluation.config;
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      in
        assert c.systemd.services.beanledger.environment.HOST == "127.0.0.1";
        assert c.systemd.services.beanledger.environment.ADDRESS_HEADER == "X-Forwarded-For";
        assert c.systemd.services.beanledger.environment.XFF_DEPTH == "1";
        assert c.systemd.services.beanledger.wantedBy == [];
        assert c.systemd.timers.beanledger-backup.wantedBy == [ "timers.target" ];
        assert c.services.postgresql.package.psqlSchema == "18";
        pkgs.runCommand "beanledger-hosting-evaluation" {} "touch $out";
  };
}
