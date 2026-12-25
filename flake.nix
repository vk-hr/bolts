{
  description = "bolts development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    blood-nix = {
      url = "github:grisetio/blood-nix/v0.3.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      blood-nix,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      bloodLib = blood-nix.lib.${system};
      blood = blood-nix.packages.${system}.blood;

      # By default this reserves about 200 MB of GPU memory for even a small window, and has no
      # setting for it. See https://github.com/anomalyco/blood/issues/812.
      wgpu-native = pkgs.wgpu-native.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace src/conv.rs --replace-fail "memory_hints: Default::default()" \
            "memory_hints: wgt::MemoryHints::Manual { suballocated_device_memory_block_size: 4194304..4194304 }"
        '';
      });

      blood-ui = blood-nix.packages.${system}.blood-ui.override { inherit wgpu-native; };

      # A commit from Blood's `dev` branch, built with the release above. We run every test on both,
      # to notice breaking changes early. See docs/decisions/0010-blood-versions.md.
      blood-dev = pkgs.stdenv.mkDerivation {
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
          blood.cc
          blood.lld
        ];
        env.BLOOD_CC = "${blood.cc}/bin/clang";

        # std-store is sealed to the compiler's bytes, so nothing may change them.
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

        passthru = {
          inherit (blood) cc lld skill;
        };

        meta = blood.meta // {
          description = "Blood compiler from the dev branch";
        };
      };

      libraries = [
        blood-ui
        pkgs.fribidi
        pkgs.linux-pam
      ];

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

      testEnv = {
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

      bolts = bloodLib.buildBloodPackage {
        pname = "bolts";
        version = "0.1.0";
        src = self;
        entry = "bolts.cli.main";
        doCheck = false;
        buildInputs = libraries;
        postInstall = ''
          mkdir -p "$out/share/bolts/examples"
          cp -r pkg vendor "$out/share/bolts/"
          cp -r examples/shell "$out/share/bolts/examples/"
          ln -s ${blood}/bin/blood "$out/share/bolts/blood"
        '';
        meta.mainProgram = "bolts";
      };

      # What `nix flake check` runs, with each compiler.
      check =
        compiler: extraEnv:
        bloodLib.buildBloodPackage {
          pname = "bolts-check-${compiler.version}";
          version = "0.1.0";
          src = self;
          blood = compiler;
          entry = "bolts.cli.main";
          release = false;
          doCheck = true;
          nativeCheckInputs = [ pkgs.dbus ];
          buildInputs = libraries;
          env =
            testEnv
            // {
              # Fontconfig has no other fonts here.
              FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
            }
            // extraEnv;
          postCheck = ''
            # Not vendor/, which isn't ours to clean up.
            blood lint $(find pkg examples -name package.blood | xargs sed -n 's/^    name: "\(.*\)"/\1/p')
          '';
        };
      skillHook = ''
        if [ -n "''${BLOOD_NIX_SKILL:-}" ] && [ -e .git ]; then
          mkdir -p .agents/skills
          ln -sfn "$BLOOD_NIX_SKILL" .agents/skills/blood
        fi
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
        default = bloodLib.mkDevShell {
          src = self;
          buildInputs = libraries;
          packages = [ pkgs.dbus ];
          env = testEnv;
          shellHook = skillHook;
        };
        dev = bloodLib.mkDevShell {
          src = self;
          blood = blood-dev;
          buildInputs = libraries;
          packages = [ pkgs.dbus ];
          env = testEnv // {
            BLOOD_CC = "${blood.cc}/bin/clang";
          };
          shellHook = skillHook;
        };
      };

      checks.${system} = {
        release = check blood { };
        inherit bolts;
        dev = check blood-dev { BLOOD_CC = "${blood.cc}/bin/clang"; };
      };
    };
}
