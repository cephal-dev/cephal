#!/usr/bin/env bash
# Packs the Linux release build as a .deb.
#
#   cd client
#   flutter build linux --release --build-name=1.2.0
#   linux/packaging/build_deb.sh 1.2.0          → build/deb/cephal_1.2.0_amd64.deb
#
# Layout: the Flutter bundle in /opt/cephal, `cephal` and `cephal-update` in /usr/bin, the menu entry and its
# icons in /usr/share. The user's data lives in ~/.local/share/cephal/data (FR-11.12), which the
# package never touches: installing, updating or removing it keeps the notes.
# Needs dpkg-dev (dpkg-shlibdeps), and ImageMagick for the smaller icons (optional).
set -euo pipefail
cd "$(dirname "$0")/../.."
HERE=linux/packaging
VERSION=${1:-$(sed -n 's/^version: *\([^+]*\).*/\1/p' pubspec.yaml)}
ARCH=amd64
BUNDLE=build/linux/x64/release/bundle
OUT=build/deb
ROOT=$OUT/cephal_${VERSION}_${ARCH}
# Rounded with a margin, as the desktop's other app icons (the square one is for the stores).
ICON=assets/icon/icon_linux.png

[ -x "$BUNDLE/cephal" ] || { echo "no release build in $BUNDLE: run flutter build linux --release" >&2; exit 1; }
if [ -z "$(ls assets/dictionaries/*.dic 2>/dev/null)" ]; then
  echo "warning: no Hunspell dictionary in assets/dictionaries (dart run tool/fetch_dictionaries.dart);" \
       "spell check will use the system's" >&2
fi

rm -rf "$ROOT"
mkdir -p "$ROOT/DEBIAN" "$ROOT/opt/cephal" "$ROOT/usr/bin" "$ROOT/usr/share/applications"
cp -a "$BUNDLE/." "$ROOT/opt/cephal/"
ln -s /opt/cephal/cephal "$ROOT/usr/bin/cephal"
install -m 755 "$HERE/cephal-update" "$ROOT/usr/bin/cephal-update"
install -m 644 "$HERE/fr.cephal.cephal.desktop" "$ROOT/usr/share/applications/"
for size in 512 256 128 64 48; do
  dir="$ROOT/usr/share/icons/hicolor/${size}x${size}/apps"
  if command -v convert >/dev/null 2>&1; then
    mkdir -p "$dir"
    convert "$ICON" -resize "${size}x${size}" "$dir/fr.cephal.cephal.png"
  elif [ "$size" = 512 ]; then
    mkdir -p "$dir"
    cp assets/icon/icon_linux_512x512.png "$dir/fr.cephal.cephal.png"
  fi
done

# Dependencies: the system libraries the binary and the bundled plugins link to, for the distribution that
# builds the package (Ubuntu 24.04 in the release workflow). dpkg-shlibdeps wants a debian/control.
SHLIBS=$OUT/shlibs
rm -rf "$SHLIBS"
mkdir -p "$SHLIBS/debian"
printf 'Source: cephal\n\nPackage: cephal\nArchitecture: any\n' > "$SHLIBS/debian/control"
abs_root=$(cd "$ROOT" && pwd)
mapfile -t elves < <(find "$abs_root/opt/cephal" -type f \( -name '*.so*' -o -name cephal \) \
  -exec sh -c 'head -c 4 "$1" | grep -q ELF && echo "$1"' _ {} \;)
depends=$(cd "$SHLIBS" && dpkg-shlibdeps -O --ignore-missing-info -l"$abs_root/opt/cephal/lib" \
  "${elves[@]/#/-e}" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
rm -rf "$SHLIBS"
[ -n "$depends" ] || { echo "dpkg-shlibdeps found no dependency" >&2; exit 1; }

size=$(du -sk "$ROOT" | cut -f1)
cat > "$ROOT/DEBIAN/control" <<EOF
Package: cephal
Version: $VERSION
Architecture: $ARCH
Maintainer: Cephal <noreply@github.com>
Installed-Size: $size
Depends: $depends
Recommends: libhunspell-1.7-0, pulseaudio-utils, gstreamer1.0-plugins-base, gstreamer1.0-plugins-good, avahi-daemon, curl
Section: editors
Priority: optional
Homepage: https://github.com/cephal-dev/cephal
Description: Personal notes, kept on this device
 Cephal is a local-first, block-based notebook: notes, folders, links,
 tags, tasks, search, voice notes and sync between your own devices.
 Notes are stored in ~/.local/share/cephal/data and are kept
 across updates.
 .
 Recommended packages: Hunspell for spell check, pulseaudio-utils to
 record voice notes, GStreamer plugins to play them, Avahi to find your
 other devices for the sync, curl for cephal-update.
EOF

chmod -R u+rwX,go+rX,go-w "$ROOT"
fakeroot dpkg-deb --build --root-owner-group "$ROOT" "$OUT/cephal_${VERSION}_${ARCH}.deb" >/dev/null
rm -rf "$ROOT"
echo "$OUT/cephal_${VERSION}_${ARCH}.deb"
echo "Depends: $depends"
