#!/bin/zsh
# Builds Screenpen.app (Universal: Apple Silicon + Intel) and Screenpen.dmg
set -euo pipefail
cd "$(dirname "$0")"

APP=Screenpen
BUILD=build
APPDIR=$BUILD/$APP.app
DMG=$BUILD/$APP.dmg
MIN_OS=14.0

rm -rf $BUILD
mkdir -p $BUILD/obj $APPDIR/Contents/{MacOS,Resources}

echo "▸ Compiling"
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 \
    -target $arch-apple-macos$MIN_OS \
    -module-name $APP \
    Sources/*.swift \
    -o $BUILD/obj/$APP-$arch
done
lipo -create $BUILD/obj/$APP-arm64 $BUILD/obj/$APP-x86_64 -output $APPDIR/Contents/MacOS/$APP

echo "▸ Artwork"
swift scripts/make_artwork.swift $BUILD/obj/icon.png $BUILD/obj/bg.png $BUILD/obj/bg@2x.png
ICONSET=$BUILD/obj/AppIcon.iconset
mkdir -p $ICONSET
for s in 16 32 128 256 512; do
  sips -z $s $s $BUILD/obj/icon.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) $BUILD/obj/icon.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $ICONSET -o $APPDIR/Contents/Resources/AppIcon.icns

cp Resources/Info.plist $APPDIR/Contents/Info.plist
printf 'APPL????' > $APPDIR/Contents/PkgInfo

echo "▸ Signing"
# Stable self-signed identity, so the Screen Recording permission survives rebuilds.
zsh scripts/setup_signing.sh
KC="$PWD/signing/screenpen.keychain-db"
security unlock-keychain -p screenpen "$KC"
SIGN_ID=$(security find-identity "$KC" | awk '/Screenpen Local Signing/{print $2; exit}')
# codesign only finds identities in the search list: add our keychain temporarily, then restore.
OLD_KCS=("${(@f)$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')}")
security list-keychains -d user -s "${OLD_KCS[@]}" "$KC"
codesign --force --options runtime --timestamp=none --keychain "$KC" --sign "$SIGN_ID" $APPDIR \
  || { security list-keychains -d user -s "${OLD_KCS[@]}"; exit 1; }
security list-keychains -d user -s "${OLD_KCS[@]}"
codesign -dr - $APPDIR 2>&1 | tail -1

echo "▸ Building DMG"
STAGE=$BUILD/dmg
mkdir -p $STAGE/.background
cp -R $APPDIR $STAGE/
ln -s /Applications $STAGE/Applications
tiffutil -cathidpicheck $BUILD/obj/bg.png $BUILD/obj/bg@2x.png -out $STAGE/.background/background.tiff >/dev/null

RW=$BUILD/obj/rw.dmg
hdiutil create -quiet -volname $APP -srcfolder $STAGE -fs HFS+ -format UDRW -size 60m $RW
MOUNT_DIR=$(hdiutil attach -readwrite -noverify -noautoopen $RW | awk -F'\t' '/\/Volumes\//{print $NF}')
echo "  mounted at $MOUNT_DIR"

# Finder window layout (icon positions + background). Non-fatal if Finder automation is not allowed.
osascript <<EOF || echo "  ⚠︎ Finder-Layout übersprungen (Automation nicht erlaubt)"
tell application "Finder"
  tell disk "$APP"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 548}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "$APP.app" of container window to {165, 200}
    set position of item "Applications" of container window to {495, 200}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

sync
hdiutil detach -quiet "$MOUNT_DIR" || hdiutil detach -force -quiet "$MOUNT_DIR"
hdiutil convert -quiet $RW -format UDZO -imagekey zlib-level=9 -o $DMG
rm -f $RW
echo "✔ Fertig: $DMG"
