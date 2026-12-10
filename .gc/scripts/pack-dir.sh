#!/bin/sh
# Print the newest cached gascity pack scripts dir (Gas City installs packs under <home>/.gc/cache/repos).
# Gate checks can run with HOME unset or changed, so prefer GC_HOME, then the account's real home.
for base in "${GC_HOME:-}" "$(/usr/bin/python3 -c 'import os,pwd; print(pwd.getpwuid(os.getuid()).pw_dir)' 2>/dev/null)/.gc" "${HOME:-}/.gc"; do
  [ -n "$base" ] || continue
  dir="$(ls -dt "$base"/cache/repos/*/gascity/assets/scripts 2>/dev/null | head -n 1)"
  [ -n "$dir" ] && { echo "$dir"; exit 0; }
done
exit 0
