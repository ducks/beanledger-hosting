# Copy this as a starting point; fill in hardware, SSH access and secrets on
# the actual host. It is intentionally not an installable configuration.
{ pkgs, ... }: {
  imports = [ ./hardware-configuration.nix ./modules/beanledger.nix ];

  # Replace with a reviewed release that includes the desired schema and mail
  # behavior; the Pond artifact is a known reference, not a recommendation to
  # migrate production to an older release.
  services.beanledgerHost = {
    enable = true;
    domain = "beanledger.example.invalid";
    release = pkgs.fetchzip {
      url = "https://github.com/ducks/beanledger/releases/download/v2026.08.04.1/beanledger.tar.gz";
      hash = "sha256-gv57PiVCUiz84827JH0Mq5LN2YTu00E3Wh60DNopvjE=";
      stripRoot = false;
    };
    # Enable only after restoring/initializing and verifying the database.
    startOnBoot = false;
    # Enable only after the repository and secret files have been configured.
    backup.enable = false;
  };

  networking.hostName = "beanledger";
  services.openssh.enable = true;
  services.openssh.settings = { PasswordAuthentication = false; PermitRootLogin = "no"; };
  networking.firewall.enable = true;
  # Add a normal administrator, SSH public key, wheel access, bootloader,
  # networking, and hardware configuration before using this example.
  system.stateVersion = "24.11";
}
