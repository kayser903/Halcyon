#!/bin/zsh
# Double-click to build Halcyon's installer (build/Halcyon-<version>.dmg).
# Output is also saved to build-release.log next to this file.
cd "$(dirname "$0")"
setopt pipefail
echo "Building Halcyon's DMG. This takes a few minutes…"
zsh scripts/build-release.sh 2>&1 | tee build-release.log
if [[ $? -eq 0 ]]; then
  open build
  echo "\nFinished. The DMG is in the build folder that just opened."
else
  echo "\nThe build stopped with an error. Details are in build-release.log."
fi
echo "You can close this window."
