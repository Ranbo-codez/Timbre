#!/bin/bash
# Builds Timbre.app — a menu-bar sound panel for Apple silicon Macs, macOS 14.2+.
#
#   ./build.sh            build into build/Timbre.app
#   ./build.sh --install  build, copy to ~/Applications and launch
#   ./build.sh --dmg      build and package build/Timbre.dmg
#   ./build.sh --release  build, package and sign build/Timbre.dmg (+ Timbre.dmg.sig) for a GitHub release;
#                         needs the release key in the keychain, so only the maintainer can run it
#
# Needs only Apple's Command Line Tools (xcode-select --install). No Xcode project, no dependencies.
set -e
cd "$(dirname "$0")"
VERSION=1.0.0
BUNDLE_ID=com.ranbirdhall.timbre
APP=build/Timbre.app
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources build/obj

swiftc -swift-version 5 -O -wmo -target arm64-apple-macos14.2 Sources/*.swift -o $APP/Contents/MacOS/Timbre \
  -framework AppKit -framework SwiftUI -framework CoreAudio -framework AudioToolbox -framework IOBluetooth \
  -framework CoreMotion -framework ServiceManagement -framework ApplicationServices -framework Carbon

# The icon is drawn in code (DevTools.drawIcon), so there are no binary assets in the repo.
$APP/Contents/MacOS/Timbre --icon build/obj/Timbre.iconset
iconutil -c icns build/obj/Timbre.iconset -o $APP/Contents/Resources/AppIcon.icns

cat > $APP/Contents/Info.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleName</key><string>Timbre</string>
<key>CFBundleDisplayName</key><string>Timbre</string>
<key>CFBundleExecutable</key><string>Timbre</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.2</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Timbre processes what's playing (equalizer, Spatial Audio, effects) on your Mac. Nothing is recorded or sent anywhere.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Timbre reads your AirPods' or Beats' battery and switches their noise control.</string>
<key>NSMotionUsageDescription</key><string>Timbre uses your AirPods' head tracking for Spatial Audio.</string>
<key>NSHumanReadableCopyright</key><string>© Ranbir Dhall. PolyForm Noncommercial 1.0.0.</string>
</dict></plist>
EOF

# Ad-hoc signature with a fixed designated requirement (the bundle ID) instead of the per-build hash,
# so the Accessibility permission survives rebuilds.
codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" $APP
echo "Built $APP ($VERSION)"

case "$1" in
  --install)
    pkill -x Timbre 2>/dev/null || true
    for i in $(seq 50); do pgrep -x Timbre >/dev/null || break; sleep 0.1; done   # wait until it has fully quit
    mkdir -p ~/Applications && rm -rf ~/Applications/Timbre.app && cp -R $APP ~/Applications/
    sleep 0.3 && open ~/Applications/Timbre.app
    echo "Installed to ~/Applications/Timbre.app" ;;
  --dmg|--release)
    STAGE=build/dmg && rm -rf $STAGE build/Timbre.dmg build/Timbre.dmg.sig
    mkdir -p $STAGE && cp -R $APP $STAGE/ && ln -s /Applications $STAGE/Applications
    hdiutil create -quiet -volname Timbre -srcfolder $STAGE -fs HFS+ -format UDZO -ov build/Timbre.dmg
    echo "Packaged build/Timbre.dmg"
    if [ "$1" = --release ]; then
      # The private key goes from the keychain to Timbre over a pipe: never into a file or onto a command line.
      security find-generic-password -s "Timbre release signing key" -a Timbre -w \
        | $APP/Contents/MacOS/Timbre --sign-update build/Timbre.dmg
    fi ;;
esac
