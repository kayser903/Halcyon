#!/bin/zsh
# Double-click to publish Halcyon on GitHub: creates the public repository (if needed), uploads the
# project, and publishes the release with the DMG built by "Build DMG.command".
# After sign-in, output is also saved to publish-github.log next to this file.
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
setopt pipefail

REPO_NAME="Halcyon"
DESCRIPTION="A calm, careful, free and private Mac cleaner. Nothing is removed without your OK; everything goes to the Trash."
TOPICS=(macos swift swiftui mac-cleaner disk-cleanup storage privacy clamav open-source macos-app)
VERSION=$(ls build/Halcyon-*.dmg 2>/dev/null | head -n 1 | sed -E 's#.*/Halcyon-(.*)\.dmg#\1#')
DMG="build/Halcyon-$VERSION.dmg"

fail() { print -P "\n%F{red}Stopped:%f $1"; echo "Nothing more was changed. You can close this window."; exit 1; }

[[ -n "$VERSION" && -f "$DMG" && -f "$DMG.sha256" ]] || fail "No DMG found in the build folder. Double-click \"Build DMG.command\" first."
[[ -f "Packaging/release-notes-$VERSION.md" ]] || fail "Release notes Packaging/release-notes-$VERSION.md are missing."

echo "This will publish Halcyon $VERSION on GitHub:"
echo "  1. Create the public repository \"$REPO_NAME\" in your GitHub account (or use it if it exists)."
echo "  2. Upload this project (source, README, licence, docs). Build output and logs are left out."
echo "  3. Publish release v$VERSION with $DMG and its checksum attached."
echo
read "?Press Return to continue, or close this window to cancel. "

# GitHub's own command-line tool, for signing in and publishing.
if ! command -v gh >/dev/null; then
  command -v brew >/dev/null || fail "Homebrew wasn't found. Install it from https://brew.sh, then run this again."
  echo "\nInstalling GitHub's command-line tool (gh) with Homebrew…"
  brew install gh || fail "Couldn't install gh."
fi
if ! gh auth status --hostname github.com >/dev/null 2>&1; then
  echo "\nSigning in to GitHub. Your browser will open: enter the one-time code shown below and approve."
  gh auth login --hostname github.com --git-protocol https --web || fail "GitHub sign-in didn't finish."
fi
gh auth setup-git >/dev/null 2>&1 || true
OWNER=$(gh api user --jq .login) || fail "Couldn't read your GitHub account."
USER_ID=$(gh api user --jq .id)
FULL="$OWNER/$REPO_NAME"
echo "\nSigned in as $OWNER. Repository: https://github.com/$FULL"

exec > >(tee -a publish-github.log) 2>&1

# Fill in the repository name in the README badges and release notes.
sed -i '' "s#__GITHUB_REPO__#$FULL#g" README.md "Packaging/release-notes-$VERSION.md"

# Commit the project.
[[ -d .git ]] || git init -q -b main
git config user.name >/dev/null || git config user.name "Md Kayser Ahmed Hridoy"
git config user.email >/dev/null || git config user.email "$USER_ID+$OWNER@users.noreply.github.com"
git add -A
if git diff --cached --quiet; then
  echo "No new changes to commit."
else
  if git rev-parse --verify HEAD >/dev/null 2>&1; then
    git commit -q -m "Update for Halcyon $VERSION"
  else
    git commit -q -m "Halcyon $VERSION"
  fi
fi

# Create or reuse the repository, then push.
if gh repo view "$FULL" >/dev/null 2>&1; then
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$FULL.git"
  git push -u origin main || fail "Couldn't upload to $FULL. If that repository already has other files, tell Claude."
else
  gh repo create "$FULL" --public --description "$DESCRIPTION" --source . --remote origin --push \
    || fail "Couldn't create the repository $FULL."
fi
gh repo edit "$FULL" --description "$DESCRIPTION" ${TOPICS/#/--add-topic=} >/dev/null || echo "(Couldn't set the description or topics; you can add them on GitHub.)"

# Publish the release.
if gh release view "v$VERSION" -R "$FULL" >/dev/null 2>&1; then
  echo "Release v$VERSION already exists; uploading the DMG to it again."
  gh release upload "v$VERSION" "$DMG" "$DMG.sha256" -R "$FULL" --clobber || fail "Couldn't upload the DMG."
else
  gh release create "v$VERSION" "$DMG" "$DMG.sha256" -R "$FULL" --target main \
    --title "Halcyon $VERSION" --notes-file "Packaging/release-notes-$VERSION.md" --latest \
    || fail "Couldn't create the release."
fi

echo "\nDone! Halcyon $VERSION is published:"
echo "  Repository: https://github.com/$FULL"
echo "  Release:    https://github.com/$FULL/releases/tag/v$VERSION"
open "https://github.com/$FULL/releases/tag/v$VERSION"
echo "You can close this window."
