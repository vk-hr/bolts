# The programs that the part `services` of try.sh talks to, from the nixpkgs in flake.lock: those of tray-list,
# `notify-send`, `reply`, which uses KNotifications, WirePlumber for the part `sound`, mpv with MPRIS, and stand.py, which
# stands in for others.
let
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  pkgs = import (fetchTree lock.nodes.nixpkgs.locked) { };
  notifications = pkgs.kdePackages.knotifications;
  qt = pkgs.qt6.qtbase;
  reply = pkgs.runCommandCC "reply" { nativeBuildInputs = [ pkgs.pkg-config ]; buildInputs = [ qt notifications ]; dontWrapQtApps = true; } ''
    mkdir -p "$out/share/knotifications6"
    printf '[Global]\nName=Chat\n[Event/message]\nName=Message\nAction=Popup\n' > "$out/share/knotifications6/reply.notifyrc"
    $CXX -std=c++20 -fPIC ${./reply.cpp} -o "$out/reply" $(pkg-config --cflags --libs Qt6Gui Qt6DBus) \
      -I${pkgs.lib.getDev notifications}/include/KF6/KNotifications -L${pkgs.lib.getLib notifications}/lib -lKF6Notifications
  '';
in
pkgs.symlinkJoin {
  name = "shell-programs";
  paths = [
    (import ../tray-list/programs.nix)
    pkgs.libnotify
    pkgs.wireplumber
    (pkgs.writeShellScriptBin "reply" ''
      export QT_PLUGIN_PATH=${qt}/${qt.qtPluginPrefix} QT_QPA_PLATFORM=offscreen XDG_DATA_DIRS=${reply}/share
      exec ${reply}/reply
    '')
    (pkgs.mpv.override { scripts = [ pkgs.mpvScripts.mpris ]; })
    (pkgs.writeShellScriptBin "stand" ''
      export GI_TYPELIB_PATH=${pkgs.lib.getLib pkgs.glib}/lib/girepository-1.0:${pkgs.gobject-introspection}/lib/girepository-1.0
      exec ${pkgs.python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 -I ${./stand.py} "$@"
    '')
  ];
}
