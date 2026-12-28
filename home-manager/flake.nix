{
  description = "Home Manager configuration of waiq";

  inputs = {
    # Specify the source of Home Manager and Nixpkgs.
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=v0.8.0";
    tuicr = {
      url = "github:agavra/tuicr";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    herdr.url = "github:herdrdev/herdr/v0.9.5";
    frostline = {
      url = "git+ssh://git@github.com/waiq/frostline?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    cryptline = {
      url = "git+ssh://git@github.com/waiq/cryptline?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, home-manager, nix-flatpak, tuicr, herdr, frostline, cryptline, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      mkHome = modules: home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        extraSpecialArgs = {
          inherit system tuicr herdr frostline cryptline;
        };
        modules = [ nix-flatpak.homeManagerModules.nix-flatpak ] ++ modules;
      };
    in
    {
      # Legacy/default target kept stable during migration.
      homeConfigurations."waiq" = mkHome [ ./home.nix ];

      # Migration targets by concern.
      homeConfigurations."waiq-nix" = mkHome [
        ./modules/base.nix
      ];

      homeConfigurations."waiq-config" = mkHome [
        ./modules/base.nix
      ];

      # Profile overlays (scaffold).
      homeConfigurations."waiq-work" = mkHome [
        ./modules/base.nix
        ./profiles/work.nix
      ];

      homeConfigurations."waiq-home" = mkHome [
        ./modules/base.nix
        ./profiles/home.nix
      ];
    };
}
