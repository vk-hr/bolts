{
  description = "screws development environment";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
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
    in
    {
      packages.${system} = {
        inherit blood;
        default = blood;
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          blood
          clang
          bintools
        ];
        BLOOD_CC = "${clang}/bin/clang";
      };
    };
}
