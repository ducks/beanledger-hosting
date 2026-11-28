{ pkgs }:
let release = builtins.fromJSON (builtins.readFile ./release.json);
in pkgs.fetchzip {
  inherit (release) url hash;
  stripRoot = false;
}
