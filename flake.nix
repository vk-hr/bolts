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
        version = "0.0.22";

        src = pkgs.fetchurl {
          url = "https://github.com/anomalyco/blood/releases/download/v${finalAttrs.version}/blood-${finalAttrs.version}-linux-x86_64.tar.gz";
          hash = "sha256-8hiUUldZZ/ANdU6KnGfcapFfnY6BELZVFNz1JUfiC3s=";
        };

        bloodSource = pkgs.fetchFromGitHub {
          owner = "anomalyco";
          repo = "blood";
          tag = "v${finalAttrs.version}";
          hash = "sha256-cKTClYp7lGg7g7yUDybvZFtJP488VRgGp9hx7z3NXhI=";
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
        version = "0.0.22-dev-2026-12-25";

        src = pkgs.fetchFromGitHub {
          owner = "anomalyco";
          repo = "blood";
          rev = "52e41e610c18a712b0d3551ad414f8f1bee65552";
          hash = "sha256-9cjelHzXUDI3f54JYaq/btS2zZ4EVvw15NikMYlczIE=";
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

      # By default this reserves about 200 MB of GPU memory for even a small window, and has no
      # setting for it. See https://github.com/anomalyco/blood/issues/812.
      wgpu-native = pkgs.wgpu-native.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/conv.rs --replace-fail "memory_hints: Default::default()" \
            "memory_hints: wgt::MemoryHints::Manual { suballocated_device_memory_block_size: 4194304..4194304 }"
        '';
        # It loads Vulkan while running. An environment variable would work too, but every program
        # that the shell starts would inherit it.
        postFixup = (old.postFixup or "") + ''
          ${pkgs.patchelf}/bin/patchelf --add-rpath ${pkgs.lib.makeLibraryPath [ pkgs.vulkan-loader ]} $out/lib/libwgpu_native.so
        '';
      });

      releaseDependencies = "sha256-3bheIGVmPWzT9Rr9iqAquUXKuop5V59C9AVKdB6DsWE=";

      # What our packages link.
      libraries = [
        pkgs.wayland
        wgpu-native
        pkgs.harfbuzz
        pkgs.freetype
        pkgs.fontconfig
        pkgs.fribidi
        pkgs.libxkbcommon
        pkgs.linux-pam
      ];

      # Blood removes CPATH and similar variables, so extra folders go in a wrapper. The defines turn
      # a missing header into a build error: without them the renderer builds and then fails to start.
      cc = pkgs.writeShellScript "clang" ''
        exec ${clang}/bin/clang \
          -I${pkgs.lib.getDev pkgs.harfbuzz}/include/harfbuzz \
          -I${pkgs.lib.getDev pkgs.freetype}/include/freetype2 \
          -DUI_LINUX_HAS_WGPU=1 -DUI_LINUX_HAS_TEXT=1 "$@"
      '';

      # A bus for tests. It starts no services, and everyone may do everything on it.
      testBus = pkgs.writeText "bolts-test-bus.conf" ''
        <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
        <busconfig>
          <listen>unix:tmpdir=/tmp</listen>
          <auth>EXTERNAL</auth>
          <policy context="default">
            <allow send_destination="*" eavesdrop="false"/>
            <allow receive_sender="*"/>
            <allow own="*"/>
            <allow user="*"/>
          </policy>
        </busconfig>
      '';

      environment = {
        BLOOD_CC = "${cc}";
        # Tests of drawing use these, so that pictures are the same on every machine.
        BOLTS_TEST_DRIVER = "${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json";
        BOLTS_TEST_FONT = "${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSans.ttf";
        # For what that font lacks: Chinese, Japanese and Korean, Hindi, and emoji.
        BOLTS_TEST_FALLBACKS = pkgs.lib.concatMapStringsSep ":" (font: "${font}/share/fonts/truetype") [
          pkgs.wqy_microhei
          pkgs.lohit-fonts.devanagari
          pkgs.twitter-color-emoji
        ];
        BOLTS_TEST_BUS = "${testBus}";
      };

      shell =
        compiler:
        pkgs.mkShell (
          environment
          // {
            packages = [
              compiler
              clang
              bintools
              pkgs.dbus
            ];
            buildInputs = libraries;
          }
        );

      # The packages in package.lock, because checks have no network. Each compiler fetches its own,
      # because `dev` refuses a cache that the release made. After changing package.lock, set
      # `releaseDependencies` and the hash under `checks` to pkgs.lib.fakeHash and copy the hashes that Nix reports.
      dependencies =
        compiler: hash:
        pkgs.runCommand "bolts-dependencies-${compiler.version}"
          {
            nativeBuildInputs = [
              compiler
              pkgs.git
              pkgs.cacert
            ];
            outputHashMode = "recursive";
            outputHash = hash;
          }
          ''
            export HOME=$TMPDIR/home BLOOD_PKG_CACHE=$out
            mkdir -p $HOME $out
            cp -r ${self} source
            chmod -R u+w source
            (cd source && blood pkg fetch)
            rm -rf $out/git $out/ffi-symbols
          '';

      # What a config is built with. Not the wrapper above, because configs contain no C.
      configCompiler = pkgs.writeShellScript "blood" ''
        export BLOOD_CC=${clang}/bin/clang
        exec ${blood}/bin/blood "$@"
      '';

      bolts =
        pkgs.runCommandCC "bolts"
          {
            nativeBuildInputs = [
              blood
              clang
              bintools
            ];
            buildInputs = libraries;
            env = environment;
            meta.mainProgram = "bolts";
          }
          ''
            export HOME=$TMPDIR/home BLOOD_PKG_CACHE=$TMPDIR/packages
            mkdir -p $HOME $out/bin $out/share/bolts/examples
            cp -r ${dependencies blood releaseDependencies} $BLOOD_PKG_CACHE
            cp -r ${self} source
            chmod -R u+w source $BLOOD_PKG_CACHE
            (cd source && blood build bolts.cli.main --release -o $out/bin/bolts)
            cp -r source/pkg source/vendor $out/share/bolts/
            cp -r source/examples/shell $out/share/bolts/examples/
            ln -s ${configCompiler} $out/share/bolts/blood
          '';

      # What `nix flake check` runs, with each compiler.
      check =
        compiler: hash:
        pkgs.runCommandCC "bolts-check-${compiler.version}"
          {
            nativeBuildInputs = [
              compiler
              clang
              bintools
              pkgs.dbus
            ];
            buildInputs = libraries;
            env = environment // {
              # Fontconfig has no other fonts here.
              FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
            };
          }
          ''
            export HOME=$TMPDIR/home BLOOD_PKG_CACHE=$TMPDIR/packages
            mkdir -p $HOME
            cp -r ${dependencies compiler hash} $BLOOD_PKG_CACHE
            cp -r ${self} source
            chmod -R u+w source $BLOOD_PKG_CACHE
            cd source
            blood check
            blood test
            # Not vendor/, which isn't ours to clean up.
            blood lint $(find pkg examples -name package.blood | xargs sed -n 's/^    name: "\(.*\)"/\1/p')
            touch $out
          '';
    in
    {
      nixosModules.default = import ./nix/nixos-module.nix { inherit self; };
      homeManagerModules.default = import ./nix/hm-module.nix { inherit self; };

      packages.${system} = {
        inherit blood blood-dev bolts;
        default = bolts;
        vm-lock-test = import ./tests/vm-lock.nix {
          inherit pkgs bolts;
          nixosModule = self.nixosModules.default;
        };
      };

      devShells.${system} = {
        default = shell blood;
        dev = shell blood-dev;
      };

      checks.${system} = {
        release = check blood releaseDependencies;
        inherit bolts;
        dev = check blood-dev "sha256-3bheIGVmPWzT9Rr9iqAquUXKuop5V59C9AVKdB6DsWE=";
      };
    };
}
