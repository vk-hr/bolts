# The programs that the part `services` of try.sh talks to, from the nixpkgs in flake.lock: those of tray-list,
# `notify-send`, WirePlumber for the part `sound`, mpv with MPRIS, and stand.py, which stands in for others.
let
  lock = builtins.fromJSON (builtins.readFile ../../flake.lock);
  pkgs = import (fetchTree lock.nodes.nixpkgs.locked) { };
in
pkgs.symlinkJoin {
  name = "shell-programs";
  paths = [
    (import ../tray-list/programs.nix)
    pkgs.libnotify
    pkgs.wireplumber
    (pkgs.mpv.override { scripts = [ pkgs.mpvScripts.mpris ]; })
    (pkgs.writeShellScriptBin "stand" ''
      export GI_TYPELIB_PATH=${pkgs.lib.getLib pkgs.glib}/lib/girepository-1.0:${pkgs.gobject-introspection}/lib/girepository-1.0
      exec ${pkgs.python3.withPackages (p: [ p.pygobject3 ])}/bin/python3 -I ${./stand.py} "$@"
    '')
  ];
}
