#!/bin/sh
# Print the newest cached gascity pack scripts dir (Gas City installs packs under ~/.gc/cache/repos).
ls -dt "$HOME"/.gc/cache/repos/*/gascity/assets/scripts 2>/dev/null | head -n 1
