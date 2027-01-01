{
  description = "bolts development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    blood-nix = {
      url = "github:grisetio/blood-nix/v0.10.0";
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

      # PipeWire installs headers under include/pipewire-0.3 and include/spa-0.2 rather than
      # include/ directly; expose both via NIX_CFLAGS_COMPILE like blood-ui does for harfbuzz/freetype.
      pipewire-lib = pkgs.stdenvNoCC.mkDerivation {
        pname = "bolts-pipewire-lib";
        inherit (pkgs.pipewire) version;
        dontUnpack = true;
        dontBuild = true;
        propagatedBuildInputs = [ pkgs.pipewire ];
        setupHook = pkgs.writeText "pipewire-setup-hook.sh" ''
          export NIX_CFLAGS_COMPILE+=" -isystem ${pkgs.pipewire.dev}/include/pipewire-0.3 -isystem ${pkgs.pipewire.dev}/include/spa-0.2"
          export INCLUDE="${pkgs.pipewire.dev}/include/pipewire-0.3''${INCLUDE:+;$INCLUDE}"
        '';
        installPhase = ''
          mkdir -p "$out"
        '';
      };

      # Luau static libraries and headers built from nixpkgs' pinned luau package.
      luau-static = pkgs.luau.overrideAttrs (old: {
        cmakeFlags = [ "-DLUAU_BUILD_TESTS:BOOL=OFF" ];
        doCheck = false;
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/lib" "$out/include/Luau"
          install -Dm644 libLuau.VM.a libLuau.Compiler.a libLuau.Bytecode.a libLuau.Ast.a libLuau.Common.a "$out/lib/"
          install -Dm644 ../VM/include/*.h "$out/include/"
          install -Dm644 ../Compiler/include/*.h "$out/include/"
          install -Dm644 ../Common/include/Luau/*.h "$out/include/Luau/"
          runHook postInstall
        '';
      });

      # Thin C++ -> extern "C" shim compiled into libbolts_luau.a alongside Luau static archives.
      luau-lib = pkgs.stdenv.mkDerivation {
        pname = "bolts-luau-lib";
        inherit (pkgs.luau) version;
        src = ./pkg/bolts/luau/shim;
        buildInputs = [ luau-static ];
        buildPhase = ''
          runHook preBuild
          "$CXX" -std=c++17 -O2 -fPIC -Wall -Wextra -isystem "${luau-static}/include" -c bolts_luau.cpp -o bolts_luau.o
          "$AR" rcs libbolts_luau.a bolts_luau.o
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/lib" "$out/include"
          install -Dm644 libbolts_luau.a "$out/lib/"
          cp -r "${luau-static}/lib/"*.a "$out/lib/"
          cp -r "${luau-static}/include/"* "$out/include/"
          runHook postInstall
        '';
        setupHook = pkgs.writeText "luau-setup-hook.sh" ''
          export NIX_CFLAGS_COMPILE+=" -isystem @out@/include"
          export NIX_LDFLAGS+=" -L@out@/lib"
        '';
      };

      libraries = [
        blood-ui
        pkgs.fribidi
        pkgs.linux-pam
        pipewire-lib
        luau-lib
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
          cp -r examples/shell examples/luau-shell "$out/share/bolts/examples/"
          ln -s ${blood}/bin/blood "$out/share/bolts/blood"
        '';
        meta.mainProgram = "bolts";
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
        inherit blood bolts;
        default = bolts;
        vm-lock-test = import ./tests/vm-lock.nix {
          inherit pkgs bolts;
          nixosModule = self.nixosModules.default;
        };
        vm-greeter-test = import ./tests/vm-greeter.nix { inherit pkgs bolts; };
        vm-network-test = import ./tests/vm-network.nix {
          inherit pkgs;
          serve = bloodLib.buildBloodPackage {
            pname = "network-serve";
            version = "0.1.0";
            src = self;
            entry = "network_serve.main";
            doCheck = false;
            buildInputs = libraries;
          };
        };
      };

      devShells.${system}.default = bloodLib.mkDevShell {
        src = self;
        buildInputs = libraries;
        packages = [ pkgs.dbus pkgs.luau ];
        env = testEnv;
        shellHook = skillHook;
      };

      checks.${system} = {
        inherit bolts;
        release = bloodLib.buildBloodPackage {
          pname = "bolts-check-${blood.version}";
          version = "0.1.0";
          src = self;
          entry = "bolts.cli.main";
          release = false;
          doCheck = true;
          nativeCheckInputs = [ pkgs.dbus pkgs.luau ];
          buildInputs = libraries;
          env = testEnv // {
            # Fontconfig has no other fonts here.
            FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
          };
          postCheck = ''
            # Not vendor/, which isn't ours to clean up.
            blood lint $(find pkg examples -name package.blood | xargs sed -n 's/^    name: "\(.*\)"/\1/p')
          '';
        };
      };
    };
}
