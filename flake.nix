{
  description = "Declarative coding agent config for nix-darwin and NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    {
      lib = import ./lib { lib = nixpkgs.lib; };
      darwinModules.default = import ./modules/darwin.nix;
      nixosModules.default = import ./modules/nixos.nix;
    };
}
