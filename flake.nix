{
  description = "Declarative agent skills for nix-darwin";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { nixpkgs, ... }:
    {
      lib = import ./lib { lib = nixpkgs.lib; };
      darwinModules.default = import ./modules/darwin.nix;
    };
}
