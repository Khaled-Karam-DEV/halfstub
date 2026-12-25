#!/bin/sh
# Builds the web demo on Vercel, which has no Flutter of its own.
# The version and the commit are the ones CI uses.
set -eu
version=$(sed -n 's/^ *FLUTTER_VERSION: *//p' .github/workflows/ci.yml)
commit=$(sed -n 's/^ *FLUTTER_COMMIT: *//p' .github/workflows/ci.yml)
sdk=/tmp/flutter
git clone --quiet --depth 1 --branch "$version" https://github.com/flutter/flutter.git "$sdk"
test "$(git -C "$sdk" rev-parse HEAD)" = "$commit"
export PATH="$sdk/bin:$PATH"
flutter --disable-analytics
flutter pub get --enforce-lockfile
flutter build web --release --no-web-resources-cdn
find build/web -name '*.symbols' -delete
