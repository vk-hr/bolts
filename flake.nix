{
  description = "bolts development environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      # Blood links its standard library with lld; GNU ld rejects it.
      bintools = pkgs.llvmPackages.bintools;
      clang = pkgs.llvmPackages.clang.override { inherit bintools; };

      blood = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "blood";
        version = "0.0.19";

        src = pkgs.fetchurl {
          url = "https://github.com/anomalyco/blood/releases/download/v${finalAttrs.version}/blood-${finalAttrs.version}-linux-x86_64.tar.gz";
          hash = "sha256-HtnBoi8mpd4EkBoM0qxOXchvx03BFRIx0wzAH4ihucg=";
        };

        bloodSource = pkgs.fetchFromGitHub {
          owner = "anomalyco";
          repo = "blood";
          tag = "v${finalAttrs.version}";
          hash = "sha256-fkkoHXXP4HP/PY4C1gzUXuVzPj5fdqMgUkXZyRf23iE=";
        };

        sourceRoot = ".";
        nativeBuildInputs = [
          clang
          bintools
          pkgs.patchelf
        ];
        env.BLOOD_CC = "${clang}/bin/clang";

        # std-store is sealed to the exact bytes of the compiler, so patching the
        # interpreter invalidates the shipped one. Patch first, then rebuild it.
        # Nothing may modify the binary afterwards.
        dontStrip = true;
        dontPatchELF = true;
        buildPhase = ''
          runHook preBuild
          export HOME=$TMPDIR/home
          mkdir -p $HOME
          patchelf --set-interpreter "$(cat $NIX_CC/nix-support/dynamic-linker)" blood blood-dev
          rm -rf std-store
          cp -r $bloodSource source
          chmod -R u+w source
          (cd source && ../blood build --std-store ../std-store)
          runHook postBuild
        '';

        # blood looks for std-store and share beside its own executable.
        installPhase = ''
          runHook preInstall
          mkdir -p $out/libexec/blood $out/bin
          cp -r blood blood-dev std-store share $out/libexec/blood/
          ln -s ../libexec/blood/blood ../libexec/blood/blood-dev $out/bin/
          runHook postInstall
        '';

        meta = {
          description = "Blood compiler and tools";
          homepage = "https://github.com/anomalyco/blood";
          license = pkgs.lib.licenses.mit;
          platforms = [ system ];
          mainProgram = "blood";
        };
      });

      # A commit from Blood's `dev` branch, built with the release above. We run every test on both,
      # to notice breaking changes early. See docs/decisions/0010-blood-versions.md.
      blood-dev = pkgs.stdenv.mkDerivation (finalAttrs: {
        pname = "blood-dev";
        version = "0.0.19-dev-2026-12-23";

        src = pkgs.fetchFromGitHub {
          owner = "anomalyco";
          repo = "blood";
          rev = "bfc2f66955e0c993fa6899611be3b1d3cf1331ec";
          hash = "sha256-j1XXbpDtHnrEQOywiwodLtW9W43hKV1rN8aLiIB11l4=";
        };

        nativeBuildInputs = [
          blood
          clang
          bintools
        ];
        env.BLOOD_CC = "${clang}/bin/clang";

        # As above: std-store is sealed to the compiler's bytes, so nothing may change them.
        dontStrip = true;
        dontPatchELF = true;
        buildPhase = ''
          runHook preBuild
          export HOME=$TMPDIR/home
          mkdir -p $HOME out
          blood build --dev blood.drive.main -o out/blood
          out/blood build --std-store out/std-store
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p $out/libexec/blood $out/bin
          cp -r out/blood out/std-store $out/libexec/blood/
          ln -s ../libexec/blood/blood $out/bin/
          runHook postInstall
        '';

        meta = blood.meta // {
          description = "Blood compiler from the dev branch";
        };
      });

      # What our packages link.
      libraries = [ pkgs.wayland ];

      shell =
        compiler:
        pkgs.mkShell {
          packages = [
            compiler
            clang
            bintools
          ];
          buildInputs = libraries;
          BLOOD_CC = "${clang}/bin/clang";
        };

      # The packages in package.lock, because checks have no network. After changing package.lock,
      # set outputHash to pkgs.lib.fakeHash and copy the hash that Nix reports.
      dependencies =
        pkgs.runCommand "bolts-dependencies"
          {
            nativeBuildInputs = [
              blood
              pkgs.git
              pkgs.cacert
            ];
            outputHashMode = "recursive";
            outputHash = "sha256-DgO4DsLWhuozSb4trUA9YDsSsmGNfERaPoty/VHMeaM=";
          }
          ''
            export HOME=$TMPDIR/home BLOOD_PKG_CACHE=$out
            mkdir -p $HOME $out
            cp -r ${self} source
            chmod -R u+w source
            (cd source && blood pkg fetch)
            rm -rf $out/git $out/ffi-symbols
          '';

      # What `nix flake check` runs, with each compiler.
      check =
        compiler:
        pkgs.runCommandCC "bolts-check-${compiler.version}"
          {
            nativeBuildInputs = [
              compiler
              clang
              bintools
            ];
            buildInputs = libraries;
            env.BLOOD_CC = "${clang}/bin/clang";
          }
          ''
            export HOME=$TMPDIR/home BLOOD_PKG_CACHE=$TMPDIR/packages
            mkdir -p $HOME
            cp -r ${dependencies} $BLOOD_PKG_CACHE
            cp -r ${self} source
            chmod -R u+w source $BLOOD_PKG_CACHE
            cd source
            blood check
            blood test
            blood lint
            touch $out
          '';
    in
    {
      packages.${system} = {
        inherit blood blood-dev;
        default = blood;
      };

      devShells.${system} = {
        default = shell blood;
        dev = shell blood-dev;
      };

      checks.${system} = {
        release = check blood;
        dev = check blood-dev;
      };
    };
}
