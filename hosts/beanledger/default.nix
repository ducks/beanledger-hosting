{ pkgs, ... }: {
  imports = [ ./disk.nix ./hardware-configuration.nix ../../modules/beanledger.nix ];
  networking.hostName = "beanledger";
  networking.useDHCP = false;
  networking.usePredictableInterfaceNames = false;
  networking.interfaces.eth0 = {
    ipv4.addresses = [
      { address = "143.198.96.75"; prefixLength = 20; }
      { address = "10.48.0.5"; prefixLength = 16; }
    ];
    ipv6.addresses = [{ address = "2604:a880:4:1d0:0:3:f1a3:8000"; prefixLength = 64; }];
  };
  networking.interfaces.eth1.ipv4.addresses = [{ address = "10.124.0.2"; prefixLength = 20; }];
  networking.defaultGateway = { address = "143.198.96.1"; interface = "eth0"; };
  networking.defaultGateway6 = { address = "2604:a880:4:1d0::1"; interface = "eth0"; };
  networking.nameservers = [ "10.124.15.254" "1.1.1.1" ];
  networking.firewall = { enable = true; allowedTCPPorts = [ 22 80 443 ]; };
  boot.loader.grub.enable = true;
  boot.kernelParams = [ "console=ttyS0,115200n8" "console=tty0" ];
  time.timeZone = "UTC";
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      PubkeyAuthentication = true;
      AllowUsers = [ "urho" ];
      X11Forwarding = false;
      MaxAuthTries = 3;
      LoginGraceTime = 30;
    };
  };
  users.users.urho = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOXxQf6YvqOwmRfzSy6U71/xiP5BTuaa9OYAGBJea23r"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGVtPFh8d+rRVIjwht4jsHmI9F8xMv3Y5wsCV0oIaB4/"
    ];
  };
  security.sudo.wheelNeedsPassword = false;
  services.postgresql.enableTCPIP = false;
  services.caddy = {
    enable = true;
    virtualHosts.":80".extraConfig = ''
      respond "BeanLedger server is being prepared." 503
    '';
  };

  services.beanledgerHost = {
    enable = true;
    domain = "dev.beanledger.coffee";
    release = import ../../release.nix { inherit pkgs; };
    startOnBoot = true;
    mailEnvironmentFile = toString (pkgs.writeText "beanledger-rehearsal-mail.env" ''
      MAIL_TRANSPORT=smtp
      SMTP_URL=smtp://127.0.0.1:1025
      MAIL_FROM=BeanLedger Test <test@dev.beanledger.coffee>
    '');
    backup.enable = false;
  };
  # Rehearsal mail stays on this host; the inbox UI is SSH-only.
  systemd.services.beanledger-mailpit = {
    wantedBy = [ "multi-user.target" ];
    after = [ "network.target" ];
    serviceConfig = {
      DynamicUser = true;
      StateDirectory = "beanledger-mailpit";
      ExecStart = "${pkgs.mailpit}/bin/mailpit --smtp 127.0.0.1:1025 --listen 127.0.0.1:8025 --database /var/lib/beanledger-mailpit/mail.db";
      Restart = "on-failure";
      NoNewPrivileges = true;
    };
  };

  services.fail2ban = {
    enable = true;
    maxretry = 5;
    bantime = "1h";
  };
  boot.kernel.sysctl = {
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.accept_source_route" = 0;
    "net.ipv6.conf.all.accept_source_route" = 0;
    "kernel.dmesg_restrict" = 1;
  };
  systemd.services.beanledger.serviceConfig = {
    PrivateTmp = true;
    ProtectSystem = "strict";
    ProtectHome = true;
    ProtectKernelTunables = true;
    ProtectKernelModules = true;
    ProtectControlGroups = true;
    RestrictSUIDSGID = true;
    CapabilityBoundingSet = "";
    UMask = "0077";
  };
  nix.settings.trusted-users = [ "root" "urho" ];
  environment.systemPackages = with pkgs; [ curl git htop jq nodejs_22 restic ripgrep ];
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.gc = { automatic = true; dates = "weekly"; options = "--delete-older-than 30d"; };
  services.journald.extraConfig = "SystemMaxUse=256M";
  system.stateVersion = "26.05";
}
