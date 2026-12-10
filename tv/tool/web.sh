#!/bin/sh
# Builds the app for the web into ../app/, where revision serves it at /app/:
# the one built thing in what's served, kept so the TV app's code can be tried
# in a browser. Run from anywhere: sh tv/tool/web.sh
set -e
cd "$(dirname "$0")/.."
flutter build web --release --base-href /app/ --no-web-resources-cdn

# Only what this build loads (dart2js with CanvasKit, the full one or Chromium's),
# and no WAVs: the page plays the sounds as AAC from app/sounds/, a tenth the size.
rsync -a --delete \
  --exclude 'sounds/' \
  --exclude 'canvaskit/skwasm*' --exclude 'canvaskit/wimp*' --exclude 'canvaskit/webparagraph/' \
  --exclude '*.symbols' --exclude '*.map' --exclude 'flutter_service_worker.js' \
  --exclude 'assets/assets/sounds/' \
  build/web/ ../app/

mkdir -p ../app/sounds
for wav in assets/sounds/*.wav; do
  m4a="../app/sounds/$(basename "$wav" .wav).m4a"
  [ "$m4a" -nt "$wav" ] || afconvert -f m4af -d aac -b 96000 "$wav" "$m4a"
done
du -sh ../app
