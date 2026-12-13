#!/usr/bin/env bash
set -euo pipefail
# Use a minimal Flutter project: merely importing a different main.dart in the
# full app still registers all its web plugins (including Google sign-in).
root="$(pwd)"
output="$(realpath -m "${1:-build/activities-review}")"
base="${2:-/}"
isolated="$(mktemp -d)"
trap 'rm -rf "$isolated"' EXIT
flutter create --platforms=web --no-pub --project-name gradeflow "$isolated"
mkdir -p "$isolated/lib/os/activities" "$isolated/lib/models" "$isolated/lib/config" "$isolated/lib/services" "$isolated/assets/fonts" "$isolated/assets/images/activities"
cp lib/os/activities/*.dart "$isolated/lib/os/activities/"
cp lib/models/student.dart "$isolated/lib/models/"
cp lib/theme.dart lib/activities_review_main.dart "$isolated/lib/"
cp lib/config/instructos_design.dart "$isolated/lib/config/"
cp lib/services/browser_fullscreen_{stub,web}.dart "$isolated/lib/services/"
cp assets/fonts/Roboto-Variable.ttf assets/fonts/OFL-Roboto.txt "$isolated/assets/fonts/"
cp assets/images/activities/*.jpg "$isolated/assets/images/activities/"
cat > "$isolated/pubspec.yaml" <<'YAML'
name: gradeflow
publish_to: none
version: 1.0.0
environment:
  sdk: ^3.6.0
dependencies:
  flutter:
    sdk: flutter
  web: 1.1.1
flutter:
  uses-material-design: true
  assets:
    - assets/images/activities/
  fonts:
    - family: RobotoLocal
      fonts:
        - asset: assets/fonts/Roboto-Variable.ttf
          weight: 400
        - asset: assets/fonts/Roboto-Variable.ttf
          weight: 700
YAML
(
  cd "$isolated"
  flutter pub get
  flutter build web --release --no-wasm-dry-run --no-web-resources-cdn \
    --target lib/activities_review_main.dart --output "$output" --base-href "$base"
)
sed "s|<base href=\"/\">|<base href=\"$base\">|" "$root/web/teacher_appearance_review_index.html" > "$output/index.html"
test -s "$output/main.dart.js"
test -s "$output/assets/assets/fonts/Roboto-Variable.ttf"
grep -q RobotoLocal "$output/assets/FontManifest.json"
grep -q "connect-src 'self' data: blob:" "$output/index.html"
! grep -q 'google-signin-client_id' "$output/index.html"
