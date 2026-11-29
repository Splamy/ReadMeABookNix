{
  description = "ReadMeABook packaged natively for NixOS";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
  in {
    packages.${system}.default = pkgs.callPackage ./package.nix {};

    nixosModules.default = {pkgs, ...}: {
      imports = [./module.nix];
      services.readmeabook.package = pkgs.lib.mkDefault (pkgs.callPackage ./package.nix {});
    };
  };
}
