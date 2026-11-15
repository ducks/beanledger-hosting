{ pkgs, ... }: {
  services.beanledgerHost = {
    enable = true;
    domain = "beanledger.example.invalid";
    release = pkgs.emptyDirectory;
    backup.enable = true;
  };
  fileSystems."/" = { device = "/dev/disk/by-label/evaluation-only"; fsType = "ext4"; };
  boot.loader.grub.enable = false;
  system.stateVersion = "24.11";
}
