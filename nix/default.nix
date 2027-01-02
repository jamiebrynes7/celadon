{ pkgs }:
let
  fs = pkgs.lib.fileset;

  goModule = args: pkgs.buildGoModule ({
    version = "0.0.0";
    # Without the frontend, so that a change to it doesn't rebuild this.
    src = fs.toSource {
      root = ../.;
      fileset = fs.unions [ ../go.mod ../go.sum ../cmd ../internal ];
    };
    vendorHash = "sha256-5E/wThDw1ee+QN66Hs7fhvS3kVvjrnaUvhw9Cbz+msw=";
  } // args);

  server = goModule {
    pname = "celadon";
    subPackages = [ "cmd/server" ];
    # They run in go-check.
    doCheck = false;
    postInstall = "mv $out/bin/server $out/bin/celadon";
  };

  # `go vet` and all Go tests.
  go-check = goModule {
    pname = "celadon-go-check";
    # The conversion test skips without cwebp.
    nativeCheckInputs = [ pkgs.libwebp ];
    buildPhase = ''
      runHook preBuild
      go vet ./...
      runHook postBuild
    '';
    checkPhase = ''
      runHook preCheck
      go test ./...
      runHook postCheck
    '';
    installPhase = "touch $out";
  };

  web = import ./web.nix { inherit pkgs; };

  tracey = import ./tracey.nix { inherit pkgs; };

  # Fails on a link to a rule of the store that doesn't exist, or to an older version of one. Rules without a link are only listed.
  rules-check = pkgs.runCommand "celadon-rules-check" {
    src = fs.toSource {
      root = ../.;
      fileset = fs.unions [ ../.config/tracey ../docs/behaviour ../cmd ../internal ../ios ];
    };
    nativeBuildInputs = [ tracey ];
  } ''
    # tracey starts a daemon with a socket in the home folder. On a Mac the path to $TMPDIR is too long for one.
    export HOME=$(mktemp -d /tmp/tracey.XXXXXX)
    trap 'tracey kill || true; rm -rf "$HOME"' EXIT
    cd $src
    tracey query uncovered
    tracey query untested
    # Without the name, it passes if it can't read the configuration, and leaves out where a link is.
    tracey query validate --spec-impl store/celadon --deny warnings
    touch $out
  '';

  # The licences and notices to pass on with the image. The Go modules include
  # those of the development tools, which aren't in it.
  licences = pkgs.runCommand "celadon-licences" { } ''
    # Not with find's -exec, which hides a copy that fails.
    collect() {
      (cd "$1" && find . -type f \( -iname 'LICEN[SC]E*' -o -iname 'NOTICE*' -o -iname 'COPYING*' -o -iname 'PATENTS*' \) \
        ! -name '*.go') > $TMPDIR/files
      while read -r file; do
        install -Dm444 "$1/$file" "$out/third-party/$2/$file"
      done < $TMPDIR/files
    }

    install -Dm444 ${../LICENSE} $out/LICENSE
    install -Dm444 ${../NOTICE.md} $out/NOTICE.md
    mkdir $TMPDIR/go
    tar -xzf ${pkgs.go.src} -C $TMPDIR/go --strip-components=1 go/LICENSE go/PATENTS
    collect $TMPDIR/go go
    collect ${server.goModules} .
    collect ${web.licences} .
    collect ${pkgs.libwebp.src} libwebp
  '';

  image = pkgs.dockerTools.buildLayeredImage {
    name = "celadon";
    tag = "dev";

    contents = [ server pkgs.cacert ];
    # Real files rather than links, so that `docker cp` gets them.
    extraCommands = ''
      mkdir -p share/doc
      cp -r --no-preserve=mode ${licences} share/doc/celadon
    '';

    config = {
      Env = [
        "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
        # For cwebp, which converts the images it downloads.
        "PATH=${pkgs.libwebp}/bin"
        "CELADON_WEB_DIR=${web}"
      ];
      Cmd = [ "/bin/celadon" ];
      # Links the package on GHCR to the repository.
      Labels."org.opencontainers.image.source" = "https://github.com/jamiebrynes7/celadon";
    };
  };
in { inherit server go-check web licences tracey rules-check; }
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux { inherit image; }
