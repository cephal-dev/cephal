#!/usr/bin/env bash
# Packs the release build of the macOS app as a disk image: Cephal.app next to a link to /Applications,
# so the user drags one onto the other.
#
#   cd client && flutter build macos --release && macos/packaging/build_dmg.sh 1.2.0
#
# Writes build/macos/dmg/cephal-<version>-macos.dmg. Signing and notarization, when the secrets exist, are
# done by .github/workflows/release.yml around this script.
set -euo pipefail

version=${1:?usage: build_dmg.sh <version>}
cd "$(dirname "$0")/../.."

app=build/macos/Build/Products/Release/Cephal.app
[ -d "$app" ] || { echo "$app is missing: run flutter build macos --release first" >&2; exit 1; }

out=build/macos/dmg
stage=$out/stage
rm -rf "$out"
mkdir -p "$stage"
# ditto keeps the bundle's symbolic links and extended attributes (signatures).
ditto "$app" "$stage/Cephal.app"
ln -s /Applications "$stage/Applications"

dmg=$out/cephal-$version-macos.dmg
hdiutil create -volname Cephal -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg"
rm -rf "$stage"
echo "$dmg"
