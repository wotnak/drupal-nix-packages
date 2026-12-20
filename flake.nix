{
  description = "Drupal and farmOS PHP runtimes and Composer applications";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      mkPackages = import ./default.nix;
      forSystems = nixpkgs.lib.genAttrs [ "aarch64-linux" "x86_64-linux" ];
      instances = forSystems (system: mkPackages { pkgs = nixpkgs.legacyPackages.${system}; });
    in
    {
      lib = { inherit mkPackages; };
      packages = forSystems (system: instances.${system}.packages);
      checks = forSystems (system: instances.${system}.checks);
    };
}
