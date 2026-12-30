# Celadon's frontend, checked, tested and built from web/. The Go app
# serves the folder that CELADON_WEB_DIR names.
{ pkgs }:
let
  fs = pkgs.lib.fileset;
  root = ../web;
in pkgs.buildNpmPackage {
  pname = "celadon-web";
  version = "0.0.0";

  # Without what a local `npm ci` or build leaves behind.
  src = fs.toSource {
    inherit root;
    fileset = fs.difference root
      (fs.unions [ (fs.maybeMissing (root + "/node_modules")) (fs.maybeMissing (root + "/dist")) ]);
  };

  # Takes each package's hash from package-lock.json, so there is no other
  # hash to update with it.
  npmDeps = pkgs.importNpmLock { npmRoot = root; };
  npmConfigHook = pkgs.importNpmLock.npmConfigHook;

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    npm run check
    npm test
    runHook postCheck
  '';

  # Three.js is all that ships to the browser. Its licence isn't in `out`, which
  # the server serves.
  outputs = [ "out" "licences" ];
  installPhase = ''
    runHook preInstall
    cp -r dist $out
    install -D node_modules/three/LICENSE $licences/three/LICENSE
    runHook postInstall
  '';
}
