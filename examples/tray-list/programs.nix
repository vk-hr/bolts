# Two real programs with a tray item for try.sh, from the nixpkgs in flake.lock: `tray-gtk` uses
# libayatana-appindicator and `tray-qt` uses QSystemTrayIcon.
let
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  pkgs = import (fetchTree lock.nodes.nixpkgs.locked) { };
  inherit (pkgs) lib;
  typelibs = map (p: lib.getOutput "out" p) (
    with pkgs;
    [
      libayatana-appindicator
      gtk3
      glib
      gobject-introspection
      pango
      gdk-pixbuf
      at-spi2-core
      harfbuzz
    ]
  );
in
pkgs.symlinkJoin {
  name = "tray-programs";
  paths = [
    pkgs.sway-unwrapped
    (pkgs.writeShellScriptBin "tray-gtk" ''
      export GI_TYPELIB_PATH=${lib.makeSearchPath "lib/girepository-1.0" typelibs}
      export GDK_PIXBUF_MODULE_FILE=${pkgs.librsvg}/${pkgs.gdk-pixbuf.moduleDir}.cache
      exec ${pkgs.python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 -I ${./gtk.py}
    '')
    (pkgs.writeShellScriptBin "tray-qt" ''
      export QT_PLUGIN_PATH=${pkgs.qt6.qtwayland}/${pkgs.qt6.qtbase.qtPluginPrefix}:${pkgs.qt6.qtbase}/${pkgs.qt6.qtbase.qtPluginPrefix}
      exec ${pkgs.python3.withPackages (p: [ p.pyqt6 ])}/bin/python3 -I ${./qt.py}
    '')
  ];
}
