{
  description = "Unofficial Nix package for the official DeepSeek Harness desktop Linux release (deepseek-ai/deepseek-harness)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];

      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in
    {
      packages = forAllSystems (pkgs: rec {
        deepseek-harness = pkgs.callPackage ./package.nix { };
        default = deepseek-harness;
      });

      apps = forAllSystems (
        pkgs:
        let
          pkg = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
        in
        {
          default = {
            type = "app";
            program = nixpkgs.lib.getExe pkg;
            meta = {
              description = "DeepSeek Harness desktop (official Linux release)";
            };
          };
        }
      );

      checks = forAllSystems (pkgs: {
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      });
    };
}
