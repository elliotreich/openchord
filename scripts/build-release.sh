#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(<"$ROOT/VERSION")"
DIST="$ROOT/dist"
APP="$DIST/OpenChord.app"
usage() {
  echo "Usage: $0 --test | --public" >&2
  exit 2
}

case "${1:-}" in
  --test) ARCHIVE="OpenChord-$VERSION-macOS-test.zip" ;;
  --public)
    ARCHIVE="OpenChord-$VERSION-macOS.zip"
    : "${OPENCHORD_NOTARY_PROFILE:?Set OPENCHORD_NOTARY_PROFILE to an existing notarytool keychain profile.}"
    ;;
  *) usage ;;
esac
[[ "$#" -eq 1 ]] || usage

if [[ -z "${OPENCHORD_SIGNING_IDENTITY:-}" || "${OPENCHORD_SIGNING_IDENTITY}" == "-" ]]; then
  echo 'Set OPENCHORD_SIGNING_IDENTITY to an Apple code-signing identity.' >&2
  exit 1
fi

if [[ "$1" == "--public" && "${OPENCHORD_SIGNING_IDENTITY}" == "Apple Development:"* ]]; then
  echo 'Public distribution requires a Developer ID Application certificate.' >&2
  exit 1
fi
"$BASH" "$ROOT/package-app.sh"
signature="$(codesign -dv --verbose=4 "$APP" 2>&1)"
if ! grep -Eq '^Authority=(Apple Development|Developer ID Application):' <<< "$signature"; then
  echo 'The app needs an Apple Development or Developer ID Application signature.' >&2
  exit 1
fi
cd "$DIST"
partial="$(mktemp "$DIST/.release.XXXXXXXX")"
trap 'rm -f "$partial"' EXIT
if [[ "$1" == "--public" ]]; then
  if ! grep -q '^Authority=Developer ID Application:' <<< "$signature"; then
    echo 'Public distribution requires a Developer ID Application certificate.' >&2
    exit 1
  fi
  ditto -c -k --keepParent "$APP" "$partial"
  # notarytool requires the archive extension; rename the temporary archive only.
  mv "$partial" "$partial.zip"
  partial="$partial.zip"
  xcrun notarytool submit "$partial" --keychain-profile "${OPENCHORD_NOTARY_PROFILE}" --wait
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute "$APP"
  rm -f "$partial"
fi
ditto -c -k --keepParent "$APP" "$partial"
unzip -tq "$partial"
mv "$partial" "$ARCHIVE"
shasum -a 256 "$ARCHIVE" > "$ARCHIVE.sha256"
shasum -a 256 -c "$ARCHIVE.sha256"
