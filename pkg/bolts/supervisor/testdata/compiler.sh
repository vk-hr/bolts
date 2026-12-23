# Plays the compiler: `sh -c SCRIPT LOG -o LIBRARY`.
if grep -q broken shell.blood; then echo 'shell.blood:1: broken'; exit 1; fi
if grep -q slow shell.blood; then echo building >> "$0"; sleep 60; fi
cat shell.blood extra > "$2"
