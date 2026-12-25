#!/bin/sh
# Releases Lords of Llewsac: one version for the web game and the store apps.
#
#   sh tv/tool/release.sh 1.4.0
#
# The Release button at https://testers.revision.site/admin/#releases does the same
# from GitHub's main, with no checkout (.github/workflows/start-release.yml).
#
# Sets the version in tv/pubspec.yaml, commits "Release Lords of Llewsac 1.4.0", tags v1.4.0, and pushes main
# and the tag to GitHub (origin) and revision. revision serves the tag at
# https://conquest--v1-4-0.revision.site/ for good. On GitHub, the tag starts the
# Android builds workflow, which publishes the signed APKs and App Bundle, and
# sends the version to testers on Google Play and TestFlight (stores.yml).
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

# What testers are told is written at https://testers.revision.site/admin/#releases,
# and goes in the tag, where the stores' uploads read it.
notes=$(node agent.mjs --call testers read_news '{}' | node -e '
  const [app, version] = process.argv.slice(1);
  const news = JSON.parse(require("node:fs").readFileSync(0, "utf8")).find((n) => n.app_name === app && n.version === version);
  if (!news) { console.error(`Write the notes for ${app} ${version} first: https://testers.revision.site/admin/#releases`); process.exit(1); }
  if ([...news.words].length > 500) { console.error("Google Play takes 500 characters of notes; these are " + [...news.words].length + "."); process.exit(1); }
  console.log(news.words);' "Lords of Llewsac" "$version")

build=$(( $(git rev-list --count HEAD) + 1 ))
sed -i.bak -E "s/^version: .*/version: $version+$build/" tv/pubspec.yaml
rm tv/pubspec.yaml.bak
grep -q "^version: $version+$build\$" tv/pubspec.yaml ||
  { echo "Couldn't set the version in tv/pubspec.yaml." >&2; exit 1; }
# Test builds ask their player to share finished games. An Android app can't
# tell that it's one, so site/testing.json lists the builds only testers have.
# Take a build off it, and push, before promoting that build to production.
node -e '
  const fs = require("node:fs"), list = JSON.parse(fs.readFileSync("site/testing.json", "utf8"));
  list.builds = [...new Set([...list.builds, Number(process.argv[1])])];
  fs.writeFileSync("site/testing.json", JSON.stringify(list) + "\n");' "$build"

git commit -qa -m "Release Lords of Llewsac $version build $build" -m "Web and stores: Lords of Llewsac $version, build $build.${RELEASE_TRAILER:+

$RELEASE_TRAILER}"
git tag -a "v$version" --cleanup=verbatim -m "Lords of Llewsac $version ($build)" -m "$notes"
git push origin main "v$version"
git push revision main "v$version"
echo "Released $version (build $build): https://conquest--v$(echo "$version" | tr . -).revision.site/"
