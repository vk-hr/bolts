# Plays the shell: `sh -c SCRIPT LOG CONFIG`. The first line of a "library" says what to do.
log() { echo "$1" >> "$0"; }
log "start $$"
while read -r line; do
  log "$line"
  case "$line" in
    '{"Load"'*)
      build=${line#*:*:}; build=${build%%,*}
      library=${line#*'"library":"'}; library=${library%%'"'*}
      read -r what < "$library"
      case "$what" in
        refused) echo "{\"Failed\":{\"build\":$build,\"message\":\"no\"}}" >&0; continue ;;
        deaf) exec sleep 60 < /dev/null ;;
        stuck) log 'stuck here'; exec sleep 60 ;;
        early) echo 'trap: early' >&2; exit 101 ;;
      esac
      echo "{\"Loaded\":{\"build\":$build}}" >&0
      echo "{\"Ready\":{\"build\":$build}}" >&0
      log "drew $what" ;;
    '{"LoadLuau"'*)
      build=${line#*:*:}; build=${build%%,*}
      dir=${line#*'"dir":"'}; dir=${dir%%'"'*}
      echo "{\"Loaded\":{\"build\":$build}}" >&0
      echo "{\"Ready\":{\"build\":$build}}" >&0
      log "luau $build $dir" ;;
    '"SettingsChanged"')
      read -r what < "$1/settings.toml"
      if [ "$what" = crash ]; then echo 'trap: later' >&2; exit 101; fi ;;
  esac
done
log left
