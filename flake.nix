{
  description = "Ardia browser: Linux package and home-manager module (settings, themes, extensions, spaces)";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    # Only for checks; consumers bring their own.
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
    }:
    let
      linux = [ "x86_64-linux" ];
      all = linux ++ [ "aarch64-darwin" ];
      forAll = systems: f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAll linux (pkgs: rec {
        ardia = pkgs.callPackage ./package.nix { };
        default = ardia;
      });

      overlays.default = final: _: {
        ardia = final.callPackage ./package.nix { };
      };

      homeModules = rec {
        ardia = ./modules/home.nix;
        default = ardia;
      };

      checks = forAll all (
        pkgs:
        let
          hm =
            modules:
            (home-manager.lib.homeManagerConfiguration {
              inherit pkgs;
              modules = [
                self.homeModules.default
                {
                  home = {
                    username = "test";
                    homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/test" else "/home/test";
                    stateVersion = "25.11";
                  };
                }
              ]
              ++ modules;
            }).activationPackage;
        in
        {
          sync =
            pkgs.runCommand "ardia-sync-test"
              {
                nativeBuildInputs = [
                  pkgs.bash
                  pkgs.jq
                  pkgs.gnugrep
                ];
              }
              ''
                cp -r ${./tests} tests && cp -r ${./sync} sync && chmod -R +w .
                patchShebangs tests sync
                bash tests/sync.sh sync/ardia-sync.sh && touch $out
              '';

          formatting = pkgs.runCommand "ardia-formatting" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
            nixfmt --check ${./flake.nix} ${./package.nix} ${./modules/home.nix} && touch $out
          '';

          module = hm [
            {
              programs.ardia = {
                enable = true;
                settings.tabLayout = "top";
                theme = "dusk";
                themes.dusk.dark.background = "#1e1e2e";
                hooks = { };
                extensions = [ "ghmbeldphafepmbegfdlkpapadhbakde" ];
                spaces = {
                  Personal = {
                    color = "green";
                    default = true;
                  };
                  Work = {
                    color = "blue";
                    extensions = [ "nhdogjmejiglipccpnnnanhbledajbpd" ];
                  };
                };
                spaceOrder = [
                  "Personal"
                  "Work"
                ];
              };
            }
          ];
        }
        // nixpkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
          package = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        }
      );

      formatter = forAll all (pkgs: pkgs.nixfmt);
    };
}
