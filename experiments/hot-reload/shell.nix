# Uses the compiler and nixpkgs that the repository's flake pins.
let
  flake = builtins.getFlake "git+file://${toString ../..}";
  p = flake.inputs.nixpkgs.legacyPackages.x86_64-linux;
  blood = flake.packages.x86_64-linux.blood;
  bintools = p.llvmPackages.bintools;
  clang = p.llvmPackages.clang.override { inherit bintools; };
  libs = with p; [
    wayland
    wgpu-native
    harfbuzz
    freetype
    fontconfig
  ];
  # Blood removes CPATH and similar variables, so the extra folders go in a compiler wrapper.
  # The two defines turn a missing header into a build error. Without them the renderer builds
  # and then fails at startup.
  cc = p.writeShellScript "clang" ''
    exec ${clang}/bin/clang \
      -I${p.lib.getDev p.harfbuzz}/include/harfbuzz \
      -I${p.lib.getDev p.freetype}/include/freetype2 \
      -DUI_LINUX_HAS_WGPU=1 -DUI_LINUX_HAS_TEXT=1 "$@"
  '';
in
p.mkShell {
  packages = [ blood clang bintools p.python3 p.cage p.grim p.wlrctl ] ++ libs;
  BLOOD_CC = "${cc}";
  # Lets a `cdylib` link before the program that loads it exists. Only contain.sh uses it.
  BLOOD_CC_UNDEFS = "${p.writeShellScript "clang" ''
    case " $* " in *" -shared "*) exec ${cc} "$@" -Wl,-z,undefs ;; esac
    exec ${cc} "$@"
  ''}";
  BLOOD_SOURCE = "${blood.bloodSource}";
  LD_LIBRARY_PATH = p.lib.makeLibraryPath (libs ++ [ p.vulkan-loader ]);
}
