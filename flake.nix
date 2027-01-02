{
  description = "Celadon, a web game for one player about opening booster packs";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      forSystems = systems: f: lib.genAttrs systems (system: f system nixpkgs.legacyPackages.${system});
      eachSystem = forSystems [ "aarch64-darwin" "x86_64-linux" ];
    in {
      packages = eachSystem (system: pkgs: import ./nix { inherit pkgs; });

      # The image is only built where it runs.
      checks = eachSystem (system: pkgs:
        { inherit (self.packages.${system}) go-check web rules-check; }
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux { inherit (self.packages.${system}) image; });

      devShells = eachSystem (system: pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            actionlint
            go
            golangci-lint
            gopls
            gotools
            just
            libwebp
            litecli
            nodejs
            resvg
            self.packages.${system}.tracey
          ];
        };
      } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
        # For the iPhone app, with the Xcode that is installed on the Mac.
        ios = import ./nix/ios-shell.nix { inherit pkgs; };
      });
    };
}
