#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p work/Payload
swiftc TikiMusic/ServerOrigin.swift Tests/ServerOriginChecks.swift -o work/check-server-origin
work/check-server-origin
xcodebuild -project TikiMusic.xcodeproj -scheme TikiMusic -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath work/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
app="work/DerivedData/Build/Products/Release-iphoneos/TikiMusic.app"
test -d "$app"
plutil -lint "$app/Info.plist"
cp -R "$app" work/Payload/
(
  cd work
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent Payload TikiMusic-unsigned.ipa
  shasum -a 256 TikiMusic-unsigned.ipa > TikiMusic-unsigned.ipa.sha256
)
echo "Unsigned device IPA ready in work/TikiMusic-unsigned.ipa"

