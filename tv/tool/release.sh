#!/bin/sh
# Releases Conquest: one version for the web game and the store apps.
#
#   sh tv/tool/release.sh 1.4.0
#
# Sets the version in tv/pubspec.yaml and lib/release.dart, rebuilds the web game
# into site/app/, commits "Release Conquest 1.4.0", tags v1.4.0, and pushes main
# and the tag to GitHub (origin) and revision. revision serves the tag at
# https://conquest--v1-4-0.revision.site/ for good. On GitHub, the tag starts the
# Android builds workflow, which publishes the signed APKs and App Bundle.
#
# The build number is the commit count, so a later commit always builds higher
# (Google Play and the App Store both require it). RELEASE_TRAILER, if set, is
# added to the commit message.
set -eu
version=${1:?usage: sh tv/tool/release.sh X.Y.Z}
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "The version must be X.Y.Z." >&2; exit 1; }
cd "$(git rev-parse --show-toplevel)"
[ "$(git branch --show-current)" = main ] || { echo "Release from main." >&2; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "Commit or set aside your changes first." >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then echo "v$version already exists." >&2; exit 1; fi

build=$(( $(git rev-list --count HEAD) + 1 ))
sed -i.bak -E "s/^version: .*/version: $version+$build/" tv/pubspec.yaml
rm tv/pubspec.yaml.bak
grep -q "^version: $version+$build\$" tv/pubspec.yaml ||
  { echo "Couldn't set the version in tv/pubspec.yaml." >&2; exit 1; }
printf "// Generated from pubspec.yaml by tool/brand.cjs.\nconst releaseLabel = 'v%s · Build %s';\n" "$version" "$build" > tv/lib/release.dart

sh tv/tool/web.sh
git add -A tv/pubspec.yaml tv/lib/release.dart site/app
git commit -q -m "Release Conquest $version build $build" -m "Web and stores: Conquest $version, build $build.${RELEASE_TRAILER:+

$RELEASE_TRAILER}"
git tag -a "v$version" -m "Conquest $version ($build)"
git push origin main "v$version"
git push revision main "v$version"
echo "Released $version (build $build): https://conquest--v$(echo "$version" | tr . -).revision.site/"
