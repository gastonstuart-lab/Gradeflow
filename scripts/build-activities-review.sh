#!/usr/bin/env bash
set -euo pipefail
output="${1:-build/activities-review}"
base="${2:-/}"
flutter build web --release --no-wasm-dry-run --no-web-resources-cdn \
  --target lib/activities_review_main.dart --output "$output" --base-href "$base"
sed "s|<base href=\"/\">|<base href=\"$base\">|" web/teacher_appearance_review_index.html > "$output/index.html"
test -s "$output/main.dart.js"
test -s "$output/assets/assets/fonts/Roboto-Variable.ttf"
grep -q RobotoLocal "$output/assets/FontManifest.json"
grep -q "connect-src 'self' data: blob:" "$output/index.html"
