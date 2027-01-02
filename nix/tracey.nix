# tracey, which checks the links from code and tests to the rules in docs/behaviour. nixpkgs doesn't have it, so this is the
# published binary.
{ pkgs }:
let
  version = "1.4.0";
  release = {
    aarch64-darwin = { target = "aarch64-apple-darwin"; hash = "sha256-oOab9IoCrGkjyOBnE/x1f4x07EWmiE+9RUdn+xUuAZI="; };
    x86_64-linux = { target = "x86_64-unknown-linux-gnu"; hash = "sha256-QdE2ABX2cLXZhbKWqn5yfj3Nt8oE/Hg06zXZaagsqeU="; };
  }.${pkgs.stdenv.hostPlatform.system};
in
pkgs.stdenv.mkDerivation {
  pname = "tracey";
  inherit version;
  src = pkgs.fetchurl {
    url = "https://github.com/bearcove/tracey/releases/download/v${version}/tracey-${release.target}.tar.xz";
    inherit (release) hash;
  };
  nativeBuildInputs = pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.autoPatchelfHook;
  buildInputs = pkgs.lib.optional pkgs.stdenv.hostPlatform.isLinux pkgs.stdenv.cc.cc.lib;
  dontStrip = true;
  installPhase = "install -D tracey $out/bin/tracey";
}
